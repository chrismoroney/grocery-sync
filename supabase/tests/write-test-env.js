// Gives the local "announce" function a throwaway key and points it at the stand-in for
// Apple's servers that backend.test.js runs.
import { generateKeyPairSync } from 'node:crypto';
import { writeFileSync } from 'node:fs';

const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).trim().replaceAll('\n', '\\n');
writeFileSync(new URL('../functions/.env', import.meta.url), [
  `APNS_KEY="${pem}"`,
  'APNS_KEY_ID=TESTKEY123',
  'APNS_TEAM_ID=TESTTEAM12',
  'APNS_HOST=http://host.docker.internal:54399',
  '',
].join('\n'));
