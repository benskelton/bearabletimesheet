#!/usr/bin/env node
/**
 * Emulator proof for Google IdP, tenancy, CSV, unlock audit, and superadmin gating.
 * Requires Auth 9099, Functions 5001, Firestore 8080.
 */
const API_KEY = "AIzaSyDSJ5UgqSESTuqSLy6II83luv53MnrzqIY";
const PROJECT = "bearabletimesheet";
const AUTH = "http://127.0.0.1:9099";
const FN = `http://127.0.0.1:5001/${PROJECT}/us-central1`;
const FS = `http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/(default)/documents`;

function fail(msg) {
  console.error("FAIL:", msg);
  process.exit(1);
}

function ok(msg) {
  console.log("ok:", msg);
}

async function googleSignIn(email) {
  const token = encodeURIComponent(
    JSON.stringify({
      sub: `g-${email}`,
      email,
      email_verified: true,
      name: email.split("@")[0],
    }),
  );
  const res = await fetch(
    `${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        requestUri: "http://localhost",
        postBody: `id_token=${token}&providerId=google.com`,
        returnSecureToken: true,
      }),
    },
  );
  const json = await res.json();
  if (!json.idToken) fail(`Google sign-in failed for ${email}: ${JSON.stringify(json)}`);
  if (json.providerId !== "google.com") fail(`expected google.com provider, got ${json.providerId}`);
  return json;
}

async function call(name, idToken, data = {}) {
  const res = await fetch(`${FN}/${name}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${idToken}`,
    },
    body: JSON.stringify({ data }),
  });
  const json = await res.json();
  return json;
}

function unwrap(json, label) {
  if (json.error) fail(`${label}: ${JSON.stringify(json.error)}`);
  return json.result ?? json.data ?? json;
}

async function fsGet(path, idToken) {
  const res = await fetch(`${FS}/${path}`, {
    headers: { Authorization: `Bearer ${idToken}` },
  });
  return { status: res.status, json: await res.json() };
}

async function fsPatch(path, idToken, fields) {
  const body = { fields };
  const res = await fetch(`${FS}/${path}`, {
    method: "PATCH",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${idToken}`,
    },
    body: JSON.stringify(body),
  });
  const json = await res.json();
  if (!res.ok) fail(`PATCH ${path}: ${JSON.stringify(json)}`);
  return json;
}

function ts() {
  return { timestampValue: new Date().toISOString() };
}

function str(v) {
  return { stringValue: String(v) };
}

function bool(v) {
  return { booleanValue: v };
}

function num(v) {
  return { integerValue: String(v) };
}

async function main() {
  const stamp = Date.now();
  const ownerEmail = `owner.${stamp}@example.com`;
  const workerEmail = `worker.${stamp}@example.com`;
  const otherEmail = `other.${stamp}@example.com`;
  const superEmail = "contact@bearabletimesheet.com";

  const owner = await googleSignIn(ownerEmail);
  ok(`Google IdP owner ${owner.email} provider=google.com`);
  unwrap(await call("start_session", owner.idToken), "start_session owner");
  const ws1 = unwrap(
    await call("create_workspace", owner.idToken, {
      name: "Paper Bakery",
      currency: "USD",
      timezone: "America/Los_Angeles",
    }),
    "create_workspace 1",
  );
  const ws2 = unwrap(
    await call("create_workspace", owner.idToken, {
      name: "Second Oven",
      currency: "USD",
      timezone: "America/Los_Angeles",
    }),
    "create_workspace 2",
  );
  const session = unwrap(await call("start_session", owner.idToken), "start_session memberships");
  const names = (session.memberships || []).map((m) => m.name).sort();
  if (names.length < 2) fail(`expected two memberships, got ${JSON.stringify(session.memberships)}`);
  ok(`workspace switcher data: ${names.join(", ")}`);

  const t1 = ws1.tenantId;
  const t2 = ws2.tenantId;
  await fsPatch(`tenants/${t1}/projects/p-core`, owner.idToken, {
    name: str("Core"),
    active: bool(true),
    createdAt: ts(),
    createdBy: str(owner.localId),
  });
  await fsPatch(`tenants/${t1}/projects/p-core/categories/c-build`, owner.idToken, {
    name: str("Build"),
    active: bool(true),
    createdAt: ts(),
  });
  await fsPatch(`tenants/${t2}/projects/p-oven`, owner.idToken, {
    name: str("Oven"),
    active: bool(true),
    createdAt: ts(),
    createdBy: str(owner.localId),
  });
  unwrap(
    await call("set_assignments", owner.idToken, {
      tenantId: t1,
      uid: owner.localId,
      assignedProjectIds: ["p-core"],
    }),
    "assign owner",
  );

  const tz = "America/Los_Angeles";
  const today = new Date().toLocaleDateString("en-CA", { timeZone: tz });

  const until = new Date(Date.now() + 36 * 3600 * 1000).toISOString();
  await fsPatch(`tenants/${t1}/entries/e-owner`, owner.idToken, {
    tenantId: str(t1),
    uid: str(owner.localId),
    workDate: str(today),
    projectId: str("p-core"),
    categoryId: str("c-build"),
    projectName: str("Core"),
    categoryName: str("Build"),
    description: str("Shipped the bakery ledger"),
    durationMinutes: num(90),
    editableUntil: { timestampValue: until },
    createdAt: ts(),
    updatedAt: ts(),
  });
  const reload = await fsGet(`tenants/${t1}/entries/e-owner`, owner.idToken);
  if (reload.status !== 200) fail(`reload GET owner entry ${reload.status}`);
  const minutes = Number(reload.json.fields.durationMinutes.integerValue);
  if (minutes !== 90) fail(`expected 90 minutes, got ${minutes}`);
  ok("owner entry persisted 90 min after GET");

  const t2Entry = await fsGet(`tenants/${t2}/entries/e-owner`, owner.idToken);
  if (t2Entry.status === 200) fail("owner entry leaked into second tenant");
  ok("selected tenant isolation: t1 entry is not in t2");

  unwrap(
    await call("invite_member", owner.idToken, {
      tenantId: t1,
      email: workerEmail,
      role: "worker",
      assignedProjectIds: ["p-core"],
    }),
    "invite worker",
  );
  const worker = await googleSignIn(workerEmail);
  unwrap(await call("start_session", worker.idToken), "worker start_session");
  const workerPeek = await fsGet(`tenants/${t1}/entries/e-owner`, worker.idToken);
  if (workerPeek.status !== 403) fail(`worker read owner entry status ${workerPeek.status}`);
  ok("worker cannot read owner entry");

  const other = await googleSignIn(otherEmail);
  unwrap(await call("start_session", other.idToken), "other start_session");
  const cross = await fsGet(`tenants/${t1}/entries/e-owner`, other.idToken);
  if (cross.status !== 403) fail(`stranger read t1 status ${cross.status}`);
  ok("other tenant user cannot read t1");

  const listed = await call("list_tenants", owner.idToken);
  if (!listed.error) fail("tenant admin was allowed to list_tenants");
  ok("tenant admin denied list_tenants");

  const csvJson = unwrap(
    await call("export_entries_csv", owner.idToken, {
      tenantId: t1,
      startDate: today,
      endDate: today,
    }),
    "export csv",
  );
  const csv = csvJson.csv || "";
  const header = csv.split("\n")[0];
  if (header !== "worker,date,project,category,description,hours") {
    fail(`CSV header was ${header}`);
  }
  if (!csv.includes("Shipped the bakery ledger") || !csv.includes("1.50")) {
    fail(`CSV body missing entry: ${csv}`);
  }
  ok("CSV columns worker,date,project,category,description,hours");

  const lockedUntil = new Date(Date.now() - 1000).toISOString();
  const lockedDate = "2026-08-24";
  const lockedRes = await fetch(`${FS}/tenants/${t1}/entries/e-locked`, {
    method: "PATCH",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${owner.idToken}`,
    },
    body: JSON.stringify({
      fields: {
        tenantId: str(t1),
        uid: str(worker.localId),
        workDate: str(lockedDate),
        projectId: str("p-core"),
        categoryId: str("c-build"),
        projectName: str("Core"),
        categoryName: str("Build"),
        description: str("Locked Monday"),
        durationMinutes: num(90),
        editableUntil: { timestampValue: lockedUntil },
        createdAt: ts(),
        updatedAt: ts(),
      },
    }),
  });
  if (!lockedRes.ok) {
    fail(`locked entry seed ${lockedRes.status} ${await lockedRes.text()}`);
  }
  unwrap(
    await call("unlock_day", owner.idToken, {
      tenantId: t1,
      workerUid: worker.localId,
      workDate: lockedDate,
    }),
    "unlock_day",
  );
  const audit = await fetch(
    `${FS}/tenants/${t1}/unlockAudit`,
    { headers: { Authorization: `Bearer ${owner.idToken}` } },
  );
  const auditJson = await audit.json();
  const auditText = JSON.stringify(auditJson);
  if (!auditText.includes(lockedDate) || auditText.includes("reason")) {
    fail(`unlock audit missing date or still has reason: ${auditText.slice(0, 500)}`);
  }
  ok("admin unlock wrote audit");

  const superUser = await googleSignIn(superEmail);
  unwrap(await call("start_session", superUser.idToken), "super start_session");
  const tenants = unwrap(await call("list_tenants", superUser.idToken), "list_tenants super");
  if (!Array.isArray(tenants.tenants) || tenants.tenants.length < 2) {
    fail(`superadmin list_tenants: ${JSON.stringify(tenants)}`);
  }
  const support = await fsGet(`tenants/${t1}/entries/e-owner`, superUser.idToken);
  if (support.status !== 200) fail(`superadmin support read ${support.status}`);
  ok("superadmin list + support read");

  console.log("e2e_emulator: all checks passed");
}

main().catch((err) => fail(err.stack || String(err)));
