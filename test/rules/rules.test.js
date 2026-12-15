const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { readFileSync } = require("fs");
const { resolve } = require("path");
const { setLogLevel } = require("firebase/firestore");

const RULES = readFileSync(resolve(__dirname, "../../firestore.rules"), "utf8");

let env;

function authed(uid, claims = {}) {
  return env.authenticatedContext(uid, { email_verified: true, ...claims }).firestore();
}

function futureTs(hours = 12) {
  return new Date(Date.now() + hours * 3600 * 1000);
}

function pastTs(hours = 12) {
  return new Date(Date.now() - hours * 3600 * 1000);
}

async function seed(authed) {
  await authed.firestore().doc("tenants/t1").set({
    name: "One",
    status: "active",
    createdAt: new Date(),
    createdBy: "alice",
    primaryAdminUids: ["alice"],
  });
  await authed.firestore().doc("tenants/t2").set({
    name: "Two",
    status: "active",
    createdAt: new Date(),
    createdBy: "erin",
    primaryAdminUids: ["erin"],
  });
  await authed.firestore().doc("tenants/t1/members/alice").set({
    email: "alice@example.com",
    displayName: "Alice",
    role: "admin",
    status: "active",
    assignedProjectIds: ["p1"],
    expectedMinutes: { mon: 480, tue: 480, wed: 480, thu: 480, fri: 480, sat: 0, sun: 0 },
    timezone: "UTC",
    createdAt: new Date(),
    updatedAt: new Date(),
  });
  await authed.firestore().doc("tenants/t1/members/bob").set({
    email: "bob@example.com",
    displayName: "Bob",
    role: "worker",
    status: "active",
    assignedProjectIds: ["p1"],
    expectedMinutes: { mon: 480, tue: 480, wed: 480, thu: 480, fri: 480, sat: 0, sun: 0 },
    timezone: "UTC",
    createdAt: new Date(),
    updatedAt: new Date(),
  });
  await authed.firestore().doc("tenants/t2/members/erin").set({
    email: "erin@example.com",
    displayName: "Erin",
    role: "admin",
    status: "active",
    assignedProjectIds: ["px"],
    expectedMinutes: { mon: 480, tue: 480, wed: 480, thu: 480, fri: 480, sat: 0, sun: 0 },
    timezone: "UTC",
    createdAt: new Date(),
    updatedAt: new Date(),
  });
  await authed.firestore().doc("tenants/t1/projects/p1").set({
    name: "Core",
    active: true,
    createdAt: new Date(),
    createdBy: "alice",
  });
  await authed.firestore().doc("tenants/t1/projects/p1/categories/c1").set({
    name: "Build",
    active: true,
    createdAt: new Date(),
    tenantId: "t1",
    projectId: "p1",
  });
  await authed.firestore().doc("tenants/t2/projects/px").set({
    name: "Other",
    active: true,
    createdAt: new Date(),
    createdBy: "erin",
  });
  await authed.firestore().doc("platformAdmins/root").set({
    email: "root@example.com",
    createdAt: new Date(),
  });
}

function entry(uid, overrides = {}) {
  return {
    tenantId: "t1",
    uid,
    workDate: "2026-08-30",
    projectId: "p1",
    categoryId: "c1",
    projectName: "Core",
    categoryName: "Build",
    description: "Shipped the thing",
    durationMinutes: 90,
    editableUntil: futureTs(12),
    createdAt: new Date(),
    updatedAt: new Date(),
    ...overrides,
  };
}

before(async () => {
  setLogLevel("error");
  env = await initializeTestEnvironment({
    projectId: "bts-rules",
    firestore: { rules: RULES },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await seed(ctx);
  });
});

describe("unverified email deny", () => {
  it("bob without a verified email cannot read the tenant", async () => {
    const db = env.authenticatedContext("bob", { email_verified: false }).firestore();
    await assertFails(db.doc("tenants/t1").get());
    await assertFails(db.doc("tenants/t1/members/bob").get());
  });
});

describe("unauthenticated deny", () => {
  it("cannot read tenants", async () => {
    const db = env.unauthenticatedContext().firestore();
    await assertFails(db.doc("tenants/t1").get());
  });
});

describe("cross-tenant deny", () => {
  it("bob in t1 cannot read t2", async () => {
    const db = authed("bob");
    await assertFails(db.doc("tenants/t2").get());
    await assertFails(db.doc("tenants/t2/projects/px").get());
  });
});

describe("cross-user entry deny", () => {
  it("bob cannot read alice entries", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-alice").set(entry("alice"));
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/entries/e-alice").get());
  });

  it("bob cannot create an entry as alice", async () => {
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/entries/stolen").set(entry("alice")),
    );
  });
});

describe("locked entry worker-update deny", () => {
  it("bob cannot update after editableUntil", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(
        entry("bob", { editableUntil: pastTs(1) }),
      );
    });
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/entries/e-bob").update({
        description: "too late now",
        updatedAt: new Date(),
      }),
    );
  });

  it("bob cannot change workDate or editableUntil on an open entry", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(entry("bob"));
    });
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/entries/e-bob").update({
        workDate: "2026-08-31",
        updatedAt: new Date(),
      }),
    );
    await assertFails(
      db.doc("tenants/t1/entries/e-bob").update({
        editableUntil: futureTs(40),
        updatedAt: new Date(),
      }),
    );
  });
});

describe("client entry writes go through functions", () => {
  it("bob cannot create or update entries from the client", async () => {
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/entries/own").set(entry("bob")));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(entry("bob"));
      await ctx.firestore().doc("tenants/t1/dayUnlocks/bob_2026-08-30").set({
        uid: "bob",
        workDate: "2026-08-30",
        unlockedUntil: futureTs(24),
        unlockedBy: "alice",
        createdAt: new Date(),
      });
    });
    await assertFails(
      db.doc("tenants/t1/entries/e-bob").update({
        description: "unlocked and edited",
        updatedAt: new Date(),
      }),
    );
  });
});

describe("client cannot delete entries", () => {
  it("bob cannot delete an own entry even while that day is unlocked", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(
        entry("bob", { editableUntil: pastTs(1) }),
      );
      await ctx.firestore().doc("tenants/t1/dayUnlocks/bob_2026-08-30").set({
        uid: "bob",
        workDate: "2026-08-30",
        unlockedUntil: futureTs(24),
        unlockedBy: "alice",
        createdAt: new Date(),
      });
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/entries/e-bob").delete());
  });

  it("bob cannot delete a locked entry after the unlock expires", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(
        entry("bob", { editableUntil: pastTs(1) }),
      );
      await ctx.firestore().doc("tenants/t1/dayUnlocks/bob_2026-08-30").set({
        uid: "bob",
        workDate: "2026-08-30",
        unlockedUntil: pastTs(1),
        unlockedBy: "alice",
        createdAt: new Date(),
      });
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/entries/e-bob").delete());
  });

  it("bob cannot use another worker's unlock on the same date", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(
        entry("bob", { editableUntil: pastTs(1) }),
      );
      await ctx.firestore().doc("tenants/t1/dayUnlocks/bob_2026-08-30").set({
        uid: "alice",
        workDate: "2026-08-30",
        unlockedUntil: futureTs(24),
        unlockedBy: "alice",
        createdAt: new Date(),
      });
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/entries/e-bob").delete());
  });
});

describe("unassigned project deny", () => {
  it("bob cannot get a project he is not assigned", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/projects/hidden").set({
        name: "Secret",
        active: true,
        createdAt: new Date(),
        createdBy: "alice",
      });
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/projects/hidden").get());
  });

  it("bob cannot create an entry on a project he is not assigned", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/projects/hidden").set({
        name: "Secret",
        active: true,
        createdAt: new Date(),
        createdBy: "alice",
      });
      await ctx.firestore().doc("tenants/t1/projects/hidden/categories/c-h").set({
        name: "Hidden work",
        active: true,
        createdAt: new Date(),
      });
    });
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/entries/sneak").set(
        entry("bob", { projectId: "hidden", categoryId: "c-h", projectName: "Secret" }),
      ),
    );
  });

  it("bob cannot list the project directory", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/projects/hidden").set({
        name: "Secret",
        active: true,
        createdAt: new Date(),
        createdBy: "alice",
      });
    });
    const db = authed("bob");
    await assertFails(db.collection("tenants/t1/projects").get());
  });

  it("bob can query assigned project ids", async () => {
    const db = authed("bob");
    await assertSucceeds(
      db.collection("tenants/t1/projects").where("__name__", "in", ["p1"]).get(),
    );
  });

  it("alice can list projects", async () => {
    const db = authed("alice");
    await assertSucceeds(db.collection("tenants/t1/projects").get());
  });
});

describe("platform support read gating", () => {
  it("tenant admin cannot read platformAdmins or list tenants", async () => {
    const db = authed("alice");
    await assertFails(db.doc("platformAdmins/root").get());
    await assertFails(db.collection("tenants").get());
  });

  it("platform superadmin can support-read another tenant", async () => {
    const db = authed("root");
    await assertSucceeds(db.doc("tenants/t1").get());
    await assertSucceeds(db.doc("tenants/t1/members/bob").get());
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/entries/e-bob").set(entry("bob"));
    });
    await assertSucceeds(db.doc("tenants/t1/entries/e-bob").get());
  });
});

describe("deactivated member deny", () => {
  it("deactivated bob cannot read the tenant", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/members/bob").update({
        status: "deactivated",
      });
    });
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1").get());
    await assertFails(db.doc("tenants/t1/projects/p1").get());
  });
});

describe("member timezone admin only", () => {
  it("bob cannot change timezone", async () => {
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/members/bob").update({
        timezone: "America/New_York",
        updatedAt: new Date(),
      }),
    );
  });

  it("alice can set timezone for herself and for bob", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.doc("tenants/t1/members/alice").update({
        timezone: "America/Los_Angeles",
        updatedAt: new Date(),
      }),
    );
    await assertSucceeds(
      db.doc("tenants/t1/members/bob").update({
        timezone: "Europe/London",
        updatedAt: new Date(),
      }),
    );
  });

  it("alice cannot store a junk timezone", async () => {
    const db = authed("alice");
    await assertFails(
      db.doc("tenants/t1/members/bob").update({
        timezone: "PHT",
        updatedAt: new Date(),
      }),
    );
    await assertFails(
      db.doc("tenants/t1/members/bob").update({
        timezone: "not a zone",
        updatedAt: new Date(),
      }),
    );
    await assertSucceeds(
      db.doc("tenants/t1/members/bob").update({
        timezone: "UTC",
        updatedAt: new Date(),
      }),
    );
  });
});

describe("category collection group", () => {
  it("admin can list stamped categories for their workspace", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.collectionGroup("categories")
        .where("tenantId", "==", "t1")
        .where("projectId", "in", ["p1"])
        .get(),
    );
    await assertFails(
      authed("erin").collectionGroup("categories")
        .where("tenantId", "==", "t1")
        .where("projectId", "in", ["p1"])
        .get(),
    );
    await assertSucceeds(
      authed("bob").collectionGroup("categories")
        .where("tenantId", "==", "t1")
        .where("projectId", "in", ["p1"])
        .get(),
    );
    await assertFails(
      authed("bob").collectionGroup("categories")
        .where("tenantId", "==", "t1")
        .where("projectId", "in", ["p1", "hidden"])
        .get(),
    );
  });
});

describe("category stamps", () => {
  it("alice can create a category only with path-matching tenant and project", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.doc("tenants/t1/projects/p1/categories/c-new").set({
        name: "Meet",
        active: true,
        createdAt: new Date(),
        tenantId: "t1",
        projectId: "p1",
      }),
    );
    await assertFails(
      db.doc("tenants/t1/projects/p1/categories/c-bare").set({
        name: "Meet",
        active: true,
        createdAt: new Date(),
      }),
    );
    await assertFails(
      db.doc("tenants/t1/projects/p1/categories/c-spoof").set({
        name: "Meet",
        active: true,
        createdAt: new Date(),
        tenantId: "t2",
        projectId: "p1",
      }),
    );
  });
});

describe("worker member list deny", () => {
  it("bob cannot list members", async () => {
    const db = authed("bob");
    await assertFails(db.collection("tenants/t1/members").get());
    await assertFails(db.doc("tenants/t1/members/alice").get());
    await assertSucceeds(db.doc("tenants/t1/members/bob").get());
  });
});

describe("day unlock listen", () => {
  it("bob can listen for his own unlock before it exists", async () => {
    const db = authed("bob");
    await assertSucceeds(db.doc("tenants/t1/dayUnlocks/bob_2026-08-30").get());
    await assertFails(db.doc("tenants/t1/dayUnlocks/alice_2026-08-30").get());
    await assertFails(db.doc("tenants/t1/dayUnlocks/bob_not-a-date").get());
  });

  it("bob can read his unlock and cannot read alice's", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const base = {
        workDate: "2026-08-30",
        unlockedUntil: futureTs(1),
        unlockedBy: "alice",
        createdAt: new Date(),
      };
      await ctx.firestore().doc("tenants/t1/dayUnlocks/bob_2026-08-30").set({
        ...base,
        uid: "bob",
      });
      await ctx.firestore().doc("tenants/t1/dayUnlocks/alice_2026-08-30").set({
        ...base,
        uid: "alice",
      });
    });
    const db = authed("bob");
    await assertSucceeds(db.doc("tenants/t1/dayUnlocks/bob_2026-08-30").get());
    await assertFails(db.doc("tenants/t1/dayUnlocks/alice_2026-08-30").get());
    await assertSucceeds(
      db.collection("tenants/t1/dayUnlocks").where("uid", "==", "bob").get(),
    );
    await assertFails(db.collection("tenants/t1/dayUnlocks").get());
    await assertFails(
      db.collection("tenants/t1/dayUnlocks").where("uid", "==", "alice").get(),
    );
  });
});

describe("daySaves deny", () => {
  it("clients cannot read or write daySaves", async () => {
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/daySaves/bob_2026-08-30").get());
    await assertFails(
      db.doc("tenants/t1/daySaves/bob_2026-08-30").set({
        uid: "bob",
        workDate: "2026-08-30",
      }),
    );
  });
});

describe("emailIndex deny", () => {
  it("clients cannot read or write emailIndex", async () => {
    const db = authed("alice");
    await assertFails(db.doc("emailIndex/anyone").get());
    await assertFails(db.doc("emailIndex/anyone").set({ uid: "alice" }));
    const root = authed("root");
    await assertFails(root.doc("emailIndex/anyone").get());
  });
});

describe("future workDate deny", () => {
  it("bob cannot create an entry for a far-future date", async () => {
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1/entries/future").set(
        entry("bob", { workDate: "2099-01-01" }),
      ),
    );
  });
});

describe("reportRequests deny", () => {
  it("clients cannot read or write reportRequests, even superadmin", async () => {
    const admin = authed("alice");
    await assertFails(admin.doc("reportRequests/r1").get());
    await assertFails(
      admin.doc("reportRequests/r1").set({
        tenantId: "t1",
        requesterUid: "alice",
        description: "Hours per client",
        status: "PENDING",
      }),
    );
    const root = authed("root");
    await assertFails(root.collection("reportRequests").get());
    await assertFails(
      root.doc("reportRequests/r1").set({ status: "DONE" }),
    );
  });
});

describe("platformAudit client write deny", () => {
  it("even superadmin cannot write platformAudit", async () => {
    const db = authed("root");
    await assertFails(
      db.doc("platformAudit/a1").set({
        actorUid: "root",
        action: "support_read",
        tenantId: "t1",
      }),
    );
  });
});

describe("users leftover badge fields", () => {
  it("owner cannot write badgesEnabled or badges", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("users/bob").set({
        email: "bob@example.com",
        displayName: "Bob",
        lastTenantId: "t1",
        memberships: [{ tenantId: "t1", name: "One", role: "worker", status: "active" }],
        createdAt: new Date(),
        updatedAt: new Date(),
      });
    });
    const db = authed("bob");
    await assertFails(
      db.doc("users/bob").update({
        badgesEnabled: true,
        updatedAt: new Date(),
      }),
    );
    await assertFails(
      db.doc("users/bob").update({
        badges: { firstCompleteDay: new Date() },
        updatedAt: new Date(),
      }),
    );
  });
});

describe("users lastTenantId", () => {
  async function seedUser(lastTenantId) {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("users/bob").set({
        email: "bob@example.com",
        displayName: "Bob",
        lastTenantId,
        memberships: [],
        createdAt: new Date(),
        updatedAt: new Date(),
      });
    });
  }

  it("a new user with lastTenantId null may set lastTenantId", async () => {
    await seedUser(null);
    await assertSucceeds(
      authed("bob").doc("users/bob").update({
        lastTenantId: "t1",
        updatedAt: new Date(),
      }),
    );
  });

  it("a bad lastTenantId is still rejected", async () => {
    await seedUser("t1");
    const db = authed("bob");
    for (const bad of [null, "", 42, "x".repeat(200)]) {
      await assertFails(
        db.doc("users/bob").update({ lastTenantId: bad, updatedAt: new Date() }),
      );
    }
    await assertFails(
      db.doc("users/bob").update({
        lastTenantId: 7,
        updatedAt: new Date(),
      }),
    );
    await assertSucceeds(
      db.doc("users/bob").update({ lastTenantId: "t2", updatedAt: new Date() }),
    );
  });
});

describe("category emoji", () => {
  it("alice can set and clear an emoji on a category", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.doc("tenants/t1/projects/p1/categories/c1").update({
        emoji: "✅",
      }),
    );
    // Too long for the 8-char cap.
    await assertFails(
      db.doc("tenants/t1/projects/p1/categories/c1").update({
        emoji: "123456789",
      }),
    );
  });
});

describe("tenant theme branding", () => {
  it("tenant admin may set a known theme preset", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.doc("tenants/t1").update({
        themePresetId: "amber",
        updatedAt: new Date(),
      }),
    );
  });

  it("tenant admin may clear icon fields", async () => {
    const db = authed("alice");
    await assertSucceeds(
      db.doc("tenants/t1").update({
        themePresetId: "classic",
        iconUrl: "https://example.test/a.png",
        iconPath: "tenants/t1/icon.png",
        updatedAt: new Date(),
      }),
    );
    await assertSucceeds(
      db.doc("tenants/t1").update({
        themePresetId: "classic",
        iconUrl: null,
        iconPath: null,
        updatedAt: new Date(),
      }),
    );
  });

  it("tenant admin may set each current spectrum preset", async () => {
    const db = authed("alice");
    const presets = [
      "classic",
      "coral",
      "amber",
      "sage",
      "ocean",
      "sky",
      "violet",
      "rose",
      "fog",
      "graphite",
    ];
    for (const themePresetId of presets) {
      await assertSucceeds(
        db.doc("tenants/t1").update({
          themePresetId,
          updatedAt: new Date(),
        }),
      );
    }
  });

  it("rejects unknown theme preset", async () => {
    const db = authed("alice");
    await assertFails(
      db.doc("tenants/t1").update({
        themePresetId: "neon",
        updatedAt: new Date(),
      }),
    );
  });

  it("worker cannot update theme", async () => {
    const db = authed("bob");
    await assertFails(
      db.doc("tenants/t1").update({
        themePresetId: "sage",
        updatedAt: new Date(),
      }),
    );
  });

  it("tenant admin cannot change name via branding update", async () => {
    const db = authed("alice");
    await assertFails(
      db.doc("tenants/t1").update({
        themePresetId: "classic",
        name: "Hijacked",
        updatedAt: new Date(),
      }),
    );
  });

  it("platform admin may theme any workspace", async () => {
    const db = authed("root");
    await assertSucceeds(
      db.doc("tenants/t2").update({
        themePresetId: "ocean",
        updatedAt: new Date(),
      }),
    );
  });

  it("outsider cannot update theme", async () => {
    const db = authed("erin");
    await assertFails(
      db.doc("tenants/t1").update({
        themePresetId: "coral",
        updatedAt: new Date(),
      }),
    );
  });
});

describe("tenant currency", () => {
  it("tenant admin may set the currency once, while it is unset", async () => {
    await assertSucceeds(
      authed("alice")
        .doc("tenants/t1")
        .update({ currency: "USD", updatedAt: new Date() }),
    );
  });

  it("tenant admin cannot change the currency once set", async () => {
    const db = authed("alice");
    await assertSucceeds(db.doc("tenants/t1").update({ currency: "USD" }));
    await assertFails(db.doc("tenants/t1").update({ currency: "PHP" }));
    await assertFails(
      db.doc("tenants/t1").update({ currency: "GBP", updatedAt: new Date() }),
    );
    // Not even to the same code: once set, the field is closed.
    await assertFails(db.doc("tenants/t1").update({ currency: "USD" }));
  });

  it("an explicit null counts as unset", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1").update({ currency: null });
    });
    await assertSucceeds(
      authed("alice").doc("tenants/t1").update({ currency: "EUR" }),
    );
  });

  it("platform admin cannot change it either", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1").update({ currency: "USD" });
    });
    await assertFails(
      authed("root").doc("tenants/t1").update({ currency: "GBP" }),
    );
  });

  it("rejects codes that are not three uppercase letters", async () => {
    const db = authed("alice");
    for (const currency of ["usd", "US", "USDX", "U$D", "", 840, null]) {
      await assertFails(
        db.doc("tenants/t1").update({ currency, updatedAt: new Date() }),
      );
    }
  });

  it("worker, outsider and platform admin cannot set it", async () => {
    for (const uid of ["bob", "erin", "root"]) {
      await assertFails(
        authed(uid).doc("tenants/t1").update({ currency: "GBP" }),
      );
    }
  });

  it("currency update cannot smuggle other fields", async () => {
    const db = authed("alice");
    await assertFails(
      db.doc("tenants/t1").update({ currency: "EUR", name: "Hijacked" }),
    );
    await assertFails(
      db.doc("tenants/t1").update({ currency: "EUR", themePresetId: "neon" }),
    );
  });

  it("admin cannot remove the currency once set", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1").update({ currency: "USD" });
    });
    const { deleteField } = require("firebase/firestore");
    await assertFails(
      authed("alice").doc("tenants/t1").update({ currency: deleteField() }),
    );
  });

  it("theme updates still work on a workspace with a currency", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1").update({ currency: "USD" });
    });
    await assertSucceeds(
      authed("alice").doc("tenants/t1").update({
        themePresetId: "sage",
        updatedAt: new Date(),
      }),
    );
  });
});

describe("own-data visibility", () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const f = ctx.firestore();
      await f.doc("tenants/t1/entries/e-alice").set(entry("alice"));
      await f.doc("tenants/t1/entries/e-bob").set(entry("bob"));
      await f.doc("tenants/t2/entries/e-erin").set(entry("erin", { tenantId: "t2", projectId: "px" }));
      await f.doc("users/alice").set({ email: "alice@example.com", memberships: [] });
      await f.doc("users/bob").set({ email: "bob@example.com", memberships: [] });
      await f.doc("tenants/t1/personalization/alice").set({ projectCounts: {} });
      await f.doc("tenants/t1/personalization/bob").set({ projectCounts: {} });
      await f.doc("rateLimits/bob_save_entry").set({ count: 1 });
    });
  });

  it("worker reads and queries only his own entries", async () => {
    const db = authed("bob");
    await assertSucceeds(db.doc("tenants/t1/entries/e-bob").get());
    await assertSucceeds(
      db.collection("tenants/t1/entries").where("uid", "==", "bob").get(),
    );
    await assertFails(db.collection("tenants/t1/entries").get());
    await assertFails(
      db.collection("tenants/t1/entries").where("uid", "==", "alice").get(),
    );
  });

  it("tenant admin reads her tenant's entries but not another tenant's", async () => {
    const db = authed("alice");
    await assertSucceeds(db.collection("tenants/t1/entries").get());
    await assertFails(db.doc("tenants/t2/entries/e-erin").get());
    await assertFails(db.collection("tenants/t2/entries").get());
    await assertFails(db.collection("tenants/t2/members").get());
  });

  it("platform admin can support-read entries but never write them", async () => {
    const db = authed("root", { email: "root@example.com" });
    await assertSucceeds(db.doc("tenants/t2/entries/e-erin").get());
    await assertFails(db.doc("tenants/t2/entries/e-erin").update({ durationMinutes: 15 }));
    await assertFails(db.doc("tenants/t2/entries/forged").set(entry("erin", { tenantId: "t2" })));
  });

  it("users and personalization docs are private to their owner", async () => {
    const db = authed("bob");
    await assertSucceeds(db.doc("users/bob").get());
    await assertFails(db.doc("users/alice").get());
    await assertSucceeds(db.doc("tenants/t1/personalization/bob").get());
    await assertFails(db.doc("tenants/t1/personalization/alice").get());
  });

  it("clients cannot read or reset rate limits", async () => {
    const db = authed("bob");
    await assertFails(db.doc("rateLimits/bob_save_entry").get());
    await assertFails(db.doc("rateLimits/bob_save_entry").delete());
    await assertFails(db.doc("rateLimits/bob_save_entry").set({ count: 0 }));
  });

  it("affiliate collections are closed to every client", async () => {
    for (const uid of ["bob", "alice"]) {
      const db = authed(uid);
      await assertFails(db.collection("affiliateTools").get());
      await assertFails(db.collection("affiliateRecommendations").get());
      await assertFails(db.collection("affiliateSuggestions").get());
      await assertFails(db.doc("affiliateClicks/deel").get());
      await assertFails(db.doc("affiliateClicks/deel/days/2026-10-10").get());
      await assertFails(
        db.doc("affiliateClicks/deel/days/2026-10-10").set({ count: 999 }),
      );
    }
  });
});

describe("rate history is admin-read, server-written", () => {
  const history = [
    { from: "0001-01-01", billingRateCents: 8000, payRateCents: 3000 },
    { from: "2026-11-01", billingRateCents: 9000, payRateCents: null },
  ];
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/memberRates/bob").set({ history });
    });
  });

  it("an admin reads the history but cannot add, edit or remove an entry", async () => {
    const db = authed("alice");
    const snap = await assertSucceeds(db.doc("tenants/t1/memberRates/bob").get());
    if (snap.data().history.length !== 2) throw new Error("history not read");
    const ref = db.doc("tenants/t1/memberRates/bob");
    await assertFails(ref.set({ history: [...history, { from: "2026-12-01", payRateCents: 1 }] }));
    await assertFails(ref.update({ history: [] }));
    await assertFails(ref.delete());
    await assertFails(db.doc("tenants/t1/memberRates/new").set({ history }));
  });

  it("a worker cannot read the history, their own included", async () => {
    await assertFails(authed("bob").doc("tenants/t1/memberRates/bob").get());
    await assertFails(authed("bob").collection("tenants/t1/memberRates").get());
    await assertFails(authed("erin").doc("tenants/t1/memberRates/bob").get());
  });
});

describe("hourly rates are admin-only", () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("tenants/t1/memberRates/bob").set({
        billingRateCents: 9500,
        payRateCents: 3000,
      });
    });
  });

  it("an admin can read a worker's rates but not write them", async () => {
    const db = authed("alice");
    await assertSucceeds(db.doc("tenants/t1/memberRates/bob").get());
    await assertSucceeds(db.collection("tenants/t1/memberRates").get());
    await assertFails(
      db.doc("tenants/t1/memberRates/bob").set({ billingRateCents: 1 }),
    );
  });

  it("a worker cannot read rates, not even their own", async () => {
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/memberRates/bob").get());
    await assertFails(db.collection("tenants/t1/memberRates").get());
    await assertFails(
      db.doc("tenants/t1/memberRates/bob").set({ payRateCents: 999999 }),
    );
  });

  it("another workspace's admin cannot read them", async () => {
    const db = authed("erin");
    await assertFails(db.doc("tenants/t1/memberRates/bob").get());
  });

  it("rates cannot be written onto a member doc", async () => {
    const db = authed("alice");
    await assertFails(
      db.doc("tenants/t1/members/bob").update({ payRateCents: 3000 }),
    );
  });
});

describe("project billable flag", () => {
  it("an admin can set billable to a bool, not anything else", async () => {
    const db = authed("alice");
    await assertSucceeds(db.doc("tenants/t1/projects/p1").update({ billable: true }));
    await assertFails(db.doc("tenants/t1/projects/p1").update({ billable: "yes" }));
  });

  it("a worker cannot flip billable", async () => {
    const db = authed("bob");
    await assertFails(db.doc("tenants/t1/projects/p1").update({ billable: true }));
  });
});
