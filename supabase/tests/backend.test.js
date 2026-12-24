// Makes the same requests the iOS app makes, against a local Supabase (`npm start`).
import assert from 'node:assert/strict';
import { execSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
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
