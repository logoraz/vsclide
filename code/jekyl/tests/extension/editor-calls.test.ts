import { strict as assert } from "node:assert";
import * as net from "node:net";
import { test } from "node:test";
import {
  parseChoice,
  parseConfirm,
  parseField,
  parseInput,
  parseMessage,
  parseText,
} from "../../extension/editor-calls";
import {
  ErrorCode,
  RpcClient,
  RpcError,
  decodeMessages,
  encodeMessage,
} from "../../base/jsonrpc";

test("a message has text and a level, which defaults to info", () => {
  assert.deepEqual(parseMessage({ text: "hi", level: "warning" }), {
    text: "hi",
    level: "warning",
  });
  assert.deepEqual(parseMessage({ text: "hi", level: null }), {
    text: "hi",
    level: "info",
  });
  assert.throws(() => parseMessage({ text: "hi", level: "loud" }), RpcError);
  assert.throws(() => parseMessage({ level: "info" }), RpcError);
  assert.throws(() => parseMessage(null), RpcError);
});

test("an input has a prompt and may start from a text", () => {
  assert.deepEqual(parseInput({ prompt: "Name?", default: "x" }), {
    prompt: "Name?",
    value: "x",
  });
  assert.deepEqual(parseInput({ prompt: "Name?", default: null }), {
    prompt: "Name?",
    value: undefined,
  });
});

test("a choice has a prompt and items, shown as text", () => {
  assert.deepEqual(parseChoice({ prompt: "Pick", items: ["a", 2] }), {
    prompt: "Pick",
    items: ["a", "2"],
  });
  assert.throws(() => parseChoice({ prompt: "Pick", items: "a" }), RpcError);
});

test("a confirmation, a field and an edit are checked", () => {
  assert.equal(parseConfirm({ text: "Sure?" }), "Sure?");
  assert.equal(parseField({ field: "selection" }), "selection");
  assert.throws(() => parseField({ field: "cursor" }), RpcError);
  assert.equal(parseText({ text: "" }), "");
  assert.throws(() => parseText({ text: 1 }), RpcError);
});

/** Serve one connection; return the port, and what the client sent. */
function fakeClide(
  send: object,
): Promise<{ port: number; reply: Promise<object>; close: () => void }> {
  return new Promise((resolve) => {
    let received: (message: object) => void = () => undefined;
    const reply = new Promise<object>((r) => (received = r));
    const server = net.createServer((socket) => {
      socket.write(encodeMessage(send));
      let buffer: Buffer = Buffer.alloc(0);
      socket.on("data", (chunk) => {
        const decoded = decodeMessages(Buffer.concat([buffer, chunk]));
        buffer = decoded.rest;
        if (decoded.messages.length > 0) received(decoded.messages[0]);
      });
    });
    server.listen(0, "127.0.0.1", () =>
      resolve({
        port: (server.address() as net.AddressInfo).port,
        reply,
        close: () => server.close(),
      }),
    );
  });
}

test("a request of clide gets the result of the handler", async () => {
  const clide = await fakeClide({
    jsonrpc: "2.0",
    id: 7,
    method: "ui/input",
    params: { prompt: "Name?" },
  });
  const client = await RpcClient.connect(clide.port);
  try {
    client.onRequest(async (method, params) => ({ method, params }));
    assert.deepEqual(await clide.reply, {
      jsonrpc: "2.0",
      id: 7,
      result: { method: "ui/input", params: { prompt: "Name?" } },
    });
  } finally {
    client.close();
    clide.close();
  }
});

test("a failing handler, or none, answers with an error", async () => {
  const clide = await fakeClide({
    jsonrpc: "2.0",
    id: 8,
    method: "editor/insert",
    params: {},
  });
  const client = await RpcClient.connect(clide.port);
  try {
    client.onRequest(() => {
      throw new RpcError(ErrorCode.NoEditor, "No editor is open.");
    });
    assert.deepEqual(await clide.reply, {
      jsonrpc: "2.0",
      id: 8,
      error: { code: ErrorCode.NoEditor, message: "No editor is open." },
    });
  } finally {
    client.close();
    clide.close();
  }
  const other = await fakeClide({ jsonrpc: "2.0", id: 9, method: "x" });
  const second = await RpcClient.connect(other.port);
  try {
    const answer = (await other.reply) as {
      error: { code: number; message: string };
    };
    assert.equal(answer.error.code, ErrorCode.MethodNotFound);
  } finally {
    second.close();
    other.close();
  }
});
