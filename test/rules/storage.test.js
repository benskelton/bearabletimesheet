const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { readFileSync } = require("fs");
const { resolve } = require("path");
const { ref, uploadBytes, getBytes, deleteObject } = require("firebase/storage");

const RULES = readFileSync(resolve(__dirname, "../../storage.rules"), "utf8");

// 1×1 PNG. Size well under the 1MiB write cap.
const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64",
);

let env;

function ctx(uid, claims = {}) {
  return env.authenticatedContext(uid, { email_verified: true, ...claims });
}

function iconRef(context, tid = "t1") {
  return ref(context.storage(), `tenants/${tid}/icon.png`);
}

async function putPng(context, tid = "t1") {
  return uploadBytes(iconRef(context, tid), PNG, { contentType: "image/png" });
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "bts-storage",
    storage: { rules: RULES },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearStorage();
});

describe("workspace icon", () => {
  it("a tenant admin can write and delete their mark", async () => {
    const alice = ctx("alice", { adminTenants: ["t1"], memberTenants: ["t1"] });
    await assertSucceeds(putPng(alice));
    await assertSucceeds(deleteObject(iconRef(alice)));
  });

  it("a member can read the mark but cannot write it", async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await uploadBytes(iconRef(admin, "t1"), PNG, { contentType: "image/png" });
    });
    const bob = ctx("bob", { memberTenants: ["t1"] });
    await assertSucceeds(getBytes(iconRef(bob)));
    await assertFails(putPng(bob));
    await assertFails(deleteObject(iconRef(bob)));
  });

  it("another workspace's admin cannot write this mark", async () => {
    const erin = ctx("erin", { adminTenants: ["t2"], memberTenants: ["t2"] });
    await assertFails(putPng(erin, "t1"));
  });

  it("a platform admin can write any mark", async () => {
    const root = ctx("root", { platformAdmin: true });
    await assertSucceeds(putPng(root));
  });

  it("unsigned visitors cannot read or write", async () => {
    const anon = env.unauthenticatedContext();
    await assertFails(getBytes(iconRef(anon)));
    await assertFails(putPng(anon));
  });

  it("rejects a non-png content type", async () => {
    const alice = ctx("alice", { adminTenants: ["t1"], memberTenants: ["t1"] });
    await assertFails(
      uploadBytes(iconRef(alice), PNG, { contentType: "image/jpeg" }),
    );
  });
});

describe("affiliate logos", () => {
  it("anyone can read; nobody writes from the client", async () => {
    await env.withSecurityRulesDisabled(async (admin) => {
      await uploadBytes(
        ref(admin.storage(), "affiliate-logos/deel.png"),
        PNG,
        { contentType: "image/png" },
      );
    });
    const bob = ctx("bob", { memberTenants: ["t1"] });
    await assertSucceeds(getBytes(ref(bob.storage(), "affiliate-logos/deel.png")));
    await assertFails(
      uploadBytes(ref(bob.storage(), "affiliate-logos/x.png"), PNG, {
        contentType: "image/png",
      }),
    );
  });
});

describe("catch-all", () => {
  it("blocks other paths", async () => {
    const alice = ctx("alice", { adminTenants: ["t1"], memberTenants: ["t1"] });
    await assertFails(
      uploadBytes(ref(alice.storage(), "tenants/t1/other.bin"), PNG),
    );
  });
});
