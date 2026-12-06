import { strict as assert } from "node:assert";
import { test } from "node:test";
import { Session } from "../../base/session";

test("a start that fails is reported with its reason", async () => {
  const session = new Session(() => Promise.reject(new Error("no sbcl")));
  const seen: string[] = [];
  session.onState((state, failure) =>
    seen.push(failure ? `${state}:${failure}` : state),
  );
  assert.equal(session.state, "stopped");
  await assert.rejects(session.ensure());
  assert.deepEqual(seen, ["starting", "failed:no sbcl"]);
  assert.equal(session.state, "failed");
  assert.equal(session.failure, "no sbcl");
});

test("stopping a session that is starting leaves it stopped", async () => {
  const session = new Session(() => new Promise(() => undefined));
  void session.ensure().catch(() => undefined);
  assert.equal(session.state, "starting");
  void session.stop();
  assert.equal(session.state, "stopped");
});
