import { ClideProcess, LaunchOptions, startClide } from "./process";
import {
  ErrorCode,
  NotificationListener,
  RequestHandler,
  RpcClient,
  RpcError,
} from "../lib/jsonrpc";

/**
 * How long clide has to answer initialize once it has announced its
 * port. A start that has got that far answers at once; a stall here
 * would otherwise wait for ever, with nothing to show for it.
 */
const INITIALIZE_TIMEOUT_MS = 30_000;

/** Where clide is: not running, starting, answering, or failed. */
export type ClideState = "stopped" | "starting" | "ready" | "failed";

/** Receives each new state, and why when it is "failed". */
export type StateListener = (state: ClideState, failure?: string) => void;

/**
 * One clide process and its authenticated connection, started on
 * first use and restarted after the process exits.
 */
export class Session {
  private starting: Promise<RpcClient> | undefined;
  private current: ClideProcess | undefined;
  private attempt = 0;
  private status: ClideState = "stopped";
  private reason: string | undefined;
  private readonly stateListeners = new Set<StateListener>();
  private readonly notificationListeners = new Set<NotificationListener>();
  private readonly requestHandlers = new Map<string, RequestHandler>();
  private readonly exitListeners = new Set<() => void>();

  /**
   * LAUNCH is called each time clide has to be started; it may first
   * have to prepare, as by installing dependencies.
   */
  constructor(
    private readonly launch: () => LaunchOptions | Promise<LaunchOptions>,
  ) {}

  /** Where clide is now. */
  get state(): ClideState {
    return this.status;
  }

  /** Why the last start failed, while the state is "failed". */
  get failure(): string | undefined {
    return this.reason;
  }

  /** Call LISTENER at each change of state; return a function to stop. */
  onState(listener: StateListener): () => void {
    this.stateListeners.add(listener);
    return () => this.stateListeners.delete(listener);
  }

  private setState(state: ClideState, failure?: string): void {
    this.status = state;
    this.reason = failure;
    this.stateListeners.forEach((listener) => listener(state, failure));
  }

  /** True once clide has been started and has not exited. */
  get running(): boolean {
    return this.current !== undefined;
  }

  /** Return the connected client, starting clide if needed. */
  ensure(): Promise<RpcClient> {
    if (!this.starting) {
      const attempt = ++this.attempt;
      this.setState("starting");
      this.starting = this.start().then(
        (client) => {
          if (attempt === this.attempt) this.setState("ready");
          return client;
        },
        (error: unknown) => {
          this.starting = undefined;
          if (attempt === this.attempt) {
            this.setState(
              "failed",
              error instanceof Error ? error.message : String(error),
            );
          }
          throw error;
        },
      );
    }
    return this.starting;
  }

  /** Start clide if needed, send a request and return its result. */
  async request<T = unknown>(method: string, params?: unknown): Promise<T> {
    const client = await this.ensure();
    return client.request<T>(method, params);
  }

  /**
   * Call LISTENER for each notification clide sends, across restarts.
   * Returns a function that removes the listener.
   */
  onNotification(listener: NotificationListener): () => void {
    this.notificationListeners.add(listener);
    return () => this.notificationListeners.delete(listener);
  }

  /**
   * Answer the requests clide makes under METHOD with HANDLER, across
   * restarts. Returns a function that removes the handler.
   */
  onRequest(method: string, handler: RequestHandler): () => void {
    this.requestHandlers.set(method, handler);
    return () => {
      if (this.requestHandlers.get(method) === handler) {
        this.requestHandlers.delete(method);
      }
    };
  }

  /** Call LISTENER when the clide process exits for any reason. */
  onExit(listener: () => void): () => void {
    this.exitListeners.add(listener);
    return () => this.exitListeners.delete(listener);
  }

  /** Close the connection and stop the process. */
  async stop(): Promise<void> {
    const starting = this.starting;
    const current = this.current;
    this.attempt++;
    this.starting = undefined;
    this.current = undefined;
    this.setState("stopped");
    const client = await starting?.catch(() => undefined);
    client?.close();
    await current?.stop();
  }

  private async start(): Promise<RpcClient> {
    const clide = await startClide(await this.launch());
    this.current = clide;
    void clide.exited.then(() => {
      if (this.current === clide) {
        this.current = undefined;
        this.starting = undefined;
        this.setState("stopped");
        this.exitListeners.forEach((listener) => listener());
      }
    });
    const client = await RpcClient.connect(clide.port);
    client.onRequest((method, params) => {
      const handler = this.requestHandlers.get(method);
      if (!handler) {
        throw new RpcError(
          ErrorCode.MethodNotFound,
          `Unknown method: ${method}`,
        );
      }
      return handler(method, params);
    });
    client.onNotification((method, params) => {
      this.notificationListeners.forEach((listener) =>
        listener(method, params),
      );
    });
    try {
      await client.request(
        "initialize",
        { token: clide.token },
        INITIALIZE_TIMEOUT_MS,
      );
    } catch (error) {
      client.close();
      await clide.stop();
      throw error;
    }
    return client;
  }
}
