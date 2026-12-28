// Makes the same requests the iOS app makes, against a local Supabase (`npm start`).
import assert from 'node:assert/strict';
import { execSync } from 'node:child_process';
import { createPrivateKey, createPublicKey, randomBytes, randomUUID, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { after, before, test } from 'node:test';
import { createClient } from '@supabase/supabase-js';

const env = JSON.parse(execSync('npx supabase --workdir ../.. status -o json', {
  encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
}));
const clients = [];

async function signUp(name) {
  const client = createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY, {
    auth: { persistSession: false },
  });
  clients.push(client);
  const { data, error } = await client.auth.signUp({
    email: `${name.toLowerCase()}-${randomUUID()}@example.com`, password: 'correct-horse', options: { data: { name } },
  });
  assert.ifError(error);
  client.uid = data.user.id;
  return client;
}

const ok = async (request) => {
  const { data, error } = await request;
  assert.ifError(error);
  return data;
};
const refused = async (request) => assert.ok((await request).error, 'expected this to be refused');
const newItem = (client, name = 'Milk') => ({
  id: randomUUID(), group_id: group, name, created_by: client.uid, created_at: new Date().toISOString(),
});
const items = (client) => ok(client.from('items').select().eq('group_id', group).order('created_at'));

let alice, bob, mallory, group;

before(async () => {
  [alice, bob, mallory] = await Promise.all(['Alice', 'Bob', 'Mallory'].map(signUp));
  group = await ok(alice.rpc('create_group', { group_name: 'Family' }));
  const { invite_code: code } = await ok(alice.from('groups').select('invite_code').eq('id', group).single());
  assert.match(code, /^[A-Z2-9]{8}$/);
  assert.equal(await ok(bob.rpc('join_group', { code: ` ${code.toLowerCase()} ` })), group);
  await ok(bob.rpc('join_group', { code })); // joining twice is harmless
});
after(() => Promise.all(clients.map((client) => client.removeAllChannels())));

test('members see the group and each other\'s names', async () => {
  const data = await ok(bob.from('groups')
    .select('id,name,invite_code,shopper_id,shopping_started_at,group_members(user_id,profiles(name))')
    .eq('id', group).single());
  assert.deepEqual(data.group_members.map((m) => m.profiles.name).sort(), ['Alice', 'Bob']);
});

test('members share one list, and resending an add is harmless', async () => {
  const item = newItem(bob);
  await ok(bob.from('items').upsert(item, { onConflict: 'id', ignoreDuplicates: true }));
  await ok(bob.from('items').upsert(item, { onConflict: 'id', ignoreDuplicates: true }));
  await ok(alice.from('items').update({ is_checked: true }).eq('id', item.id));
  const [seen, ...rest] = await items(bob);
  assert.equal(rest.length, 0);
  assert.equal(seen.is_checked, true);
  await ok(alice.from('items').delete().eq('id', item.id));
  assert.equal((await items(bob)).length, 0);
});

test('items need a name and an honest author', async () => {
  await refused(bob.from('items').insert(newItem(bob, '')));
  await refused(bob.from('items').insert({ ...newItem(bob), created_by: alice.uid }));
});

test('members can start and end a trip but not edit the group', async () => {
  const trip = (id) => ({ shopper_id: id, shopping_started_at: id && new Date().toISOString() });
  await ok(bob.from('groups').update(trip(bob.uid)).eq('id', group));
  await ok(bob.from('groups').update(trip(null)).eq('id', group));
  await refused(bob.from('groups').update(trip(alice.uid)).eq('id', group));
  await refused(bob.from('groups').update({ name: 'Mine' }).eq('id', group));
});

test('outsiders see and change nothing', async () => {
  const item = newItem(alice);
  await ok(alice.from('items').insert(item));
  for (const table of ['groups', 'group_members', 'items']) {
    assert.deepEqual(await ok(mallory.from(table).select()), [], table);
  }
  assert.deepEqual((await ok(mallory.from('profiles').select())).map((p) => p.name), ['Mallory']);
  await refused(mallory.from('items').insert(newItem(mallory)));
  await refused(mallory.from('group_members').insert({ group_id: group, user_id: mallory.uid }));
  await refused(mallory.rpc('join_group', { code: 'AAAAAAAA' }));
  await ok(mallory.from('items').delete().eq('id', item.id));
  assert.equal((await items(alice)).length, 1);
  const signedOut = createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY);
  await refused(signedOut.from('items').select());
  await refused(signedOut.rpc('create_group', { group_name: 'x' }));
});

const listen = (client) => new Promise((resolve) => {
  const heard = [];
  client.channel(`group:${group}`, { config: { private: true } })
    .on('broadcast', { event: 'changed' }, () => heard.push('changed'))
    .subscribe((status) => {
      if (status === 'SUBSCRIBED') resolve({ status, heard });
      if (status === 'CHANNEL_ERROR') resolve({ status, heard });
    });
});

test('members hear about adds, checks and deletes live; outsiders cannot listen', async () => {
  const { status, heard } = await listen(alice);
  assert.equal(status, 'SUBSCRIBED');
  assert.equal((await listen(mallory)).status, 'CHANNEL_ERROR');

  const item = newItem(bob, 'Eggs');
  const steps = [
    () => bob.from('items').insert(item),
    () => bob.from('items').update({ is_checked: true }).eq('id', item.id),
    () => bob.from('items').delete().eq('id', item.id),
  ];
  for (const [index, step] of steps.entries()) {
    await ok(step());
    for (let waited = 0; heard.length <= index && waited < 5000; waited += 50) {
      await new Promise((r) => setTimeout(r, 50));
    }
    assert.equal(heard.length, index + 1);
  }
});

test('last call belongs to the current trip and only the shopper can ring it', async () => {
  const ring = (client) => client.from('groups').update({ last_call_at: new Date().toISOString() }).eq('id', group);
  const lastCall = async () =>
    (await ok(alice.from('groups').select('last_call_at').eq('id', group).single())).last_call_at;
  const trip = (id) => ({ shopper_id: id, shopping_started_at: id && new Date().toISOString() });

  await ok(ring(bob));
  assert.equal(await lastCall(), null, 'nobody is shopping');
  await ok(bob.from('groups').update(trip(bob.uid)).eq('id', group));
  await refused(ring(alice));
  await ok(ring(bob));
  assert.notEqual(await lastCall(), null);
  await ok(bob.from('groups').update(trip(null)).eq('id', group));
  assert.equal(await lastCall(), null, 'ending the trip clears it');
});

test('the group is notified once, and only by the shopper', async () => {
  const apple = [];
  const gone = randomBytes(32).toString('hex');
  const phone = randomBytes(32).toString('hex');
  const server = createServer((request, response) => {
    let body = '';
    request.on('data', (chunk) => { body += chunk; });
    request.on('end', () => {
      const token = request.url.split('/').pop();
      apple.push({ token, headers: request.headers, body: JSON.parse(body) });
      response.writeHead(token === gone ? 410 : 200).end(token === gone ? '{"reason":"Unregistered"}' : '');
    });
  });
  await new Promise((resolve) => { server.listen(54399, '0.0.0.0', resolve); });
  const announce = async (client, kind) =>
    ok(client.functions.invoke('announce', { body: { group_id: group, kind } }));

  try {
    const register = (client, token) => client.rpc('register_device', {
      device_token: token, app_bundle_id: 'test.GrocerySync', sandbox: true,
    });
    await refused(register(mallory, 'not a token'));
    await ok(register(mallory, phone));
    await ok(register(alice, phone)); // Alice signs in on that phone instead
    await ok(register(alice, gone));
    await ok(register(bob, randomBytes(32).toString('hex')));
    await refused(alice.from('devices').select());
    const signedOut = createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY);
    await refused(signedOut.functions.invoke('announce', { body: { group_id: group, kind: 'trip_started' } }));
    await refused(alice.rpc('claim_announcement', {
      target_group: group, caller: bob.uid, announcement: 'trip_started',
    }));

    await ok(bob.from('groups')
      .update({ shopper_id: bob.uid, shopping_started_at: new Date().toISOString() }).eq('id', group));
    assert.deepEqual(await announce(alice, 'trip_started'), { sent: 0 });
    assert.deepEqual(await announce(mallory, 'trip_started'), { sent: 0 });
    assert.deepEqual(await announce(bob, 'last_call'), { sent: 0 }, 'the bell has not rung');
    assert.deepEqual(await announce(bob, 'trip_started'), { sent: 1 });
    assert.deepEqual(await announce(bob, 'trip_started'), { sent: 0 }, 'no repeats');

    assert.deepEqual(apple.map((sent) => sent.token).sort(), [gone, phone].sort());
    const { headers, body } = apple.find((sent) => sent.token === phone);
    assert.equal(headers['apns-topic'], 'test.GrocerySync');
    assert.equal(body.aps.alert.title, '🛒 Bob is at the store');
    assert.equal(body.group_id, group);
    const [header, claims, signature] = headers.authorization.replace('bearer ', '').split('.');
    const pem = readFileSync(new URL('../functions/.env', import.meta.url), 'utf8')
      .match(/APNS_KEY="(.*)"/)[1].replaceAll('\\n', '\n');
    assert.ok(verify('sha256', Buffer.from(`${header}.${claims}`), {
      key: createPublicKey(createPrivateKey(pem)), dsaEncoding: 'ieee-p1363',
    }, Buffer.from(signature, 'base64url')), 'Apple can verify the signature');

    apple.length = 0;
    await ok(bob.from('groups').update({ last_call_at: new Date().toISOString() }).eq('id', group));
    assert.deepEqual(await announce(bob, 'last_call'), { sent: 1 });
    assert.deepEqual(apple.map((sent) => sent.token), [phone], 'the removed app is forgotten');
    assert.equal(apple[0].body.aps.alert.title, '🔔 Last call from Bob!');

    await ok(alice.rpc('unregister_device', { device_token: phone }));
  } finally {
    server.close();
  }
});

test('things bought become the group\'s usuals', async () => {
  const usuals = async (client) => (await ok(client.from('groups')
    .select('usuals(name,name_key,times_bought,last_bought_at)').eq('id', group)
    .order('times_bought', { referencedTable: 'usuals', ascending: false })
    .limit(2, { referencedTable: 'usuals' }))).flatMap((g) => g.usuals.map((u) => [u.name, u.times_bought]));
  const add = async (name, isChecked) => {
    const item = newItem(bob, name);
    await ok(bob.from('items').insert(item));
    if (isChecked) await ok(alice.from('items').update({ is_checked: true }).eq('id', item.id));
    return item.id;
  };
  await ok(alice.from('usuals').delete().eq('group_id', group)); // left by earlier tests

  const ids = [await add('oat  milk', true), await add('Eggs', true), await add('Candles', false)];
  assert.deepEqual(await usuals(alice), [], 'nothing has left the basket yet');
  await ok(alice.from('items').delete().in('id', ids));
  await ok(alice.from('items').delete().eq('id', await add('Oat Milk ', true)));
  assert.deepEqual(await usuals(bob), [['Oat Milk', 2], ['Eggs', 1]]);

  assert.deepEqual(await usuals(mallory), []);
  assert.deepEqual(await ok(mallory.from('usuals').select()), []);
  await ok(mallory.from('usuals').delete().eq('group_id', group));
  await refused(bob.from('usuals').insert({ group_id: group, name_key: 'x', name: 'x' }));
  await refused(bob.from('usuals').update({ times_bought: 99 }).eq('group_id', group));

  await ok(bob.from('usuals').delete().eq('group_id', group).eq('name_key', 'oat milk'));
  assert.deepEqual(await usuals(alice), [['Eggs', 1]]);
});

test('a group with checked items can still be deleted', async () => {
  const admin = createClient(env.API_URL, env.SECRET_KEY ?? env.SERVICE_ROLE_KEY, { auth: { persistSession: false } });
  const doomed = await ok(alice.rpc('create_group', { group_name: 'Doomed' }));
  const item = { ...newItem(alice), group_id: doomed };
  await ok(alice.from('items').insert(item));
  await ok(alice.from('items').update({ is_checked: true }).eq('id', item.id));
  await ok(admin.from('groups').delete().eq('id', doomed));
  assert.deepEqual(await ok(admin.from('usuals').select().eq('group_id', doomed)), []);
});

test('notes and swaps last for the trip', async () => {
  const [milk, eggs, bread] = ['Milk', 'Eggs', 'Bread'].map((name) => newItem(bob, name));
  await ok(bob.from('items').insert([milk, eggs, bread]));
  const change = (client, item, values) => client.from('items').update(values).eq('id', item.id);
  const see = async (item) => {
    const row = await ok(alice.from('items').select('note,out_status,swap').eq('id', item.id).single());
    return [row.note, row.out_status, row.swap];
  };
  // How the app answers: only while the item is still marked as out.
  const answer = (client, item, values) => change(client, item, values).not('out_status', 'is', null);

  await ok(change(bob, milk, { note: '2 cartons' }));
  await refused(change(bob, milk, { note: '' }));
  await refused(change(bob, milk, { out_status: 'maybe' }));
  await ok(answer(bob, eggs, { out_status: 'skip', swap: null }));
  assert.deepEqual(await see(eggs), [null, null, null], 'it was never out');

  await ok(alice.from('groups')
    .update({ shopper_id: alice.uid, shopping_started_at: new Date().toISOString() }).eq('id', group));
  for (const item of [milk, eggs, bread]) await ok(change(alice, item, { out_status: 'waiting', swap: null }));
  await ok(answer(bob, milk, { out_status: 'swap', swap: 'Oat milk' }));
  await ok(answer(bob, bread, { out_status: 'swap', swap: 'Rolls' }));
  await ok(answer(bob, eggs, { out_status: 'skip', swap: null }));
  await ok(change(mallory, milk, { note: 'poison', swap: 'poison' }));
  assert.deepEqual(await see(milk), ['2 cartons', 'swap', 'Oat milk']);
  await ok(change(alice, bread, { is_checked: true }));
  await ok(alice.from('groups').update({ last_call_at: new Date().toISOString() }).eq('id', group));
  assert.deepEqual(await see(eggs), [null, 'skip', null], 'still the same trip');

  await ok(alice.from('groups').update({ shopper_id: null, shopping_started_at: null }).eq('id', group));
  assert.deepEqual(await see(milk), ['2 cartons', null, null]);
  assert.deepEqual(await see(eggs), [null, null, null]);
  assert.deepEqual(await see(bread), [null, 'swap', 'Rolls'], 'bought, so it stays as it was');
  await ok(bob.from('items').delete().in('id', [milk, eggs, bread].map((item) => item.id)));
});

test('members can leave, and the last one out closes the group', async () => {
  const stall = await ok(alice.rpc('create_group', { group_name: 'Book Club' }));
  const see = (client) => ok(client.from('groups').select('shopper_id,group_members(user_id)').eq('id', stall));
  const { invite_code: code } = await ok(alice.from('groups').select('invite_code').eq('id', stall).single());
  const leave = (client) => client.rpc('leave_group', { target_group: stall });
  await ok(bob.rpc('join_group', { code }));
  const item = { ...newItem(bob), group_id: stall };
  await ok(bob.from('items').insert(item));
  await ok(bob.from('groups')
    .update({ shopper_id: bob.uid, shopping_started_at: new Date().toISOString() }).eq('id', stall));

  await ok(leave(mallory)); // not a member, so nothing happens
  assert.equal((await see(alice))[0].group_members.length, 2);

  await ok(leave(bob));
  assert.deepEqual(await see(bob), []);
  assert.deepEqual(await see(alice), [{ shopper_id: null, group_members: [{ user_id: alice.uid }] }]);
  assert.equal((await ok(alice.from('items').select().eq('group_id', stall))).length, 1, 'their items stay');
  await ok(bob.from('items').delete().eq('id', item.id));
  assert.equal((await ok(alice.from('items').select().eq('group_id', stall))).length, 1, 'and are out of reach');

  await ok(leave(alice));
  assert.deepEqual(await see(alice), []);
  await refused(bob.rpc('join_group', { code }));
});

test('only the owner removes people, and the old code stops working', async () => {
  const stall = await ok(alice.rpc('create_group', { group_name: 'Beach House' }));
  const see = async (client) => (await ok(client.from('groups')
    .select('invite_code,created_by,shopper_id,shopping_started_at,group_members(user_id)').eq('id', stall)))[0];
  const people = async () => (await see(alice)).group_members.map((m) => m.user_id).sort();
  const remove = (client, member) => client.rpc('remove_member', { target_group: stall, member: member.uid });
  const { invite_code: code } = await see(alice);
  await ok(bob.rpc('join_group', { code }));
  await ok(mallory.rpc('join_group', { code }));
  const trip = { shopper_id: mallory.uid, shopping_started_at: new Date().toISOString() };
  await ok(mallory.from('groups').update(trip).eq('id', stall));

  await refused(remove(bob, mallory));
  await refused(remove(mallory, alice));
  await refused(remove(alice, alice));
  assert.equal((await people()).length, 3);

  await ok(remove(alice, mallory));
  assert.deepEqual(await people(), [alice.uid, bob.uid].sort());
  assert.equal(await see(mallory), undefined);
  const now = await see(bob);
  assert.deepEqual([now.shopper_id, now.shopping_started_at], [null, null], 'their trip ends');
  assert.notEqual(now.invite_code, code);
  await refused(mallory.rpc('join_group', { code }));

  // Someone else's trip carries on.
  await ok(mallory.rpc('join_group', { code: now.invite_code }));
  await ok(bob.from('groups').update({ ...trip, shopper_id: bob.uid }).eq('id', stall));
  await ok(remove(alice, mallory));
  assert.equal((await see(bob)).shopper_id, bob.uid);
  assert.notEqual((await see(bob)).shopping_started_at, null);

  // The group passes on when its owner leaves.
  await ok(alice.rpc('leave_group', { target_group: stall }));
  assert.equal((await see(bob)).created_by, bob.uid);
  assert.equal((await see(bob)).shopper_id, bob.uid);
  await refused(remove(alice, bob));
  await ok(bob.rpc('leave_group', { target_group: stall }));
});

test('any member can rename a group, even mid-trip', async () => {
  const stall = await ok(alice.rpc('create_group', { group_name: 'Beech House' }));
  const see = async () => ok(alice.from('groups').select('name,shopper_id,last_call_at').eq('id', stall).single());
  const rename = (client, name) => client.rpc('rename_group', { target_group: stall, new_name: name });
  const { invite_code: code } = await ok(alice.from('groups').select('invite_code').eq('id', stall).single());
  await ok(bob.rpc('join_group', { code }));
  await ok(alice.from('groups')
    .update({ shopper_id: alice.uid, shopping_started_at: new Date().toISOString() }).eq('id', stall));
  await ok(alice.from('groups').update({ last_call_at: new Date().toISOString() }).eq('id', stall));

  await ok(rename(bob, ' Beach House '));
  const now = await see();
  assert.equal(now.name, 'Beach House');
  assert.equal(now.shopper_id, alice.uid, 'the trip carries on');
  assert.notEqual(now.last_call_at, null);
  await refused(rename(mallory, 'Mine'));
  await refused(rename(bob, '  '));
  await refused(rename(bob, 'x'.repeat(101)));
  assert.equal((await see()).name, 'Beach House');
});

test('a forgotten password is changed with an emailed code that works once', async () => {
  const email = `forgetful-${randomUUID()}@example.com`;
  const client = createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY, { auth: { persistSession: false } });
  await ok(client.auth.signUp({ email, password: 'old-password' }));
  await ok(client.auth.signOut());
  await ok(client.auth.resetPasswordForEmail(email));

  const mail = env.MAILPIT_URL ?? env.INBUCKET_URL;
  let found;
  for (let tries = 0; !found && tries < 40; tries++) {
    await new Promise((resolve) => setTimeout(resolve, 250));
    found = (await (await fetch(`${mail}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`)).json()).messages[0];
  }
  assert.equal(found.Subject, 'Your GrocerySync code');
  const { HTML: html } = await (await fetch(`${mail}/api/v1/message/${found.ID}`)).json();
  const [, token] = html.match(/>(\d{6,10})</);

  await refused(client.auth.verifyOtp({ email, token: token === '000000' ? '111111' : '000000', type: 'recovery' }));
  await ok(client.auth.verifyOtp({ email, token, type: 'recovery' }));
  await ok(client.auth.updateUser({ password: 'new-password' }));
  await refused(client.auth.verifyOtp({ email, token, type: 'recovery' }));
  await refused(client.auth.signInWithPassword({ email, password: 'old-password' }));
  await ok(client.auth.signInWithPassword({ email, password: 'new-password' }));
});

test('deleting an account leaves shared lists alone and closes empty groups', async () => {
  const email = `leaver-${randomUUID()}@example.com`;
  const client = createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY, { auth: { persistSession: false } });
  clients.push(client);
  client.uid = (await ok(client.auth.signUp({ email, password: 'correct-horse', options: { data: { name: 'Leaver' } } }))).user.id;
  const shared = await ok(client.rpc('create_group', { group_name: 'Shared' }));
  const { invite_code: code } = await ok(client.from('groups').select('invite_code').eq('id', shared).single());
  await ok(bob.rpc('join_group', { code }));
  const alone = await ok(client.rpc('create_group', { group_name: 'Alone' }));
  const { invite_code: aloneCode } = await ok(client.from('groups').select('invite_code').eq('id', alone).single());
  const item = { ...newItem(client, 'Plums'), group_id: shared };
  await ok(client.from('items').insert(item));
  await ok(client.from('groups')
    .update({ shopper_id: client.uid, shopping_started_at: new Date().toISOString() }).eq('id', shared));

  await refused(createClient(env.API_URL, env.PUBLISHABLE_KEY ?? env.ANON_KEY).rpc('delete_account'));
  await ok(client.rpc('delete_account'));

  const left = await ok(bob.from('groups')
    .select('created_by,shopper_id,shopping_started_at,group_members(user_id),items(id,created_by)').eq('id', shared).single());
  assert.deepEqual(left, {
    created_by: bob.uid, shopper_id: null, shopping_started_at: null,
    group_members: [{ user_id: bob.uid }], items: [{ id: item.id, created_by: null }],
  });
  await refused(bob.rpc('join_group', { code: aloneCode }));
  // Their old session is still valid for a while, but no use.
  assert.deepEqual(await ok(client.from('groups').select('id')), []);
  await refused(client.rpc('join_group', { code }));
  await refused(client.rpc('create_group', { group_name: 'Ghost' }));
  await refused(client.auth.signInWithPassword({ email, password: 'correct-horse' }));
  await ok(client.auth.signUp({ email, password: 'correct-horse' })); // the email can be used again
  assert.equal((await items(alice)).length > 0, true, 'other groups are untouched');
});
