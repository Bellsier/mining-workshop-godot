const assert = require('node:assert/strict');
const {
  constants, createCipheriv, createDecipheriv, privateDecrypt, publicEncrypt, randomBytes,
} = require('node:crypto');
const { readFileSync, writeFileSync } = require('node:fs');

const [operation, keyPath, input, output] = process.argv.slice(2);
const key = readFileSync(keyPath);
const data = readFileSync(input);
const rsa = { key, oaepHash: 'sha256', padding: constants.RSA_PKCS1_OAEP_PADDING };

if (operation === 'encrypt') {
  const secret = randomBytes(32);
  const nonce = randomBytes(12);
  const sealed = publicEncrypt(rsa, secret);
  const length = Buffer.alloc(2);
  length.writeUInt16BE(sealed.length);
  const cipher = createCipheriv('aes-256-gcm', secret, nonce);
  const ciphertext = Buffer.concat([cipher.update(data), cipher.final()]);
  writeFileSync(output, Buffer.concat([length, sealed, nonce, cipher.getAuthTag(), ciphertext]));
} else {
  assert.equal(operation, 'decrypt');
  const end = 2 + data.readUInt16BE();
  const secret = privateDecrypt(rsa, data.subarray(2, end));
  const decipher = createDecipheriv('aes-256-gcm', secret, data.subarray(end, end + 12));
  decipher.setAuthTag(data.subarray(end + 12, end + 28));
  writeFileSync(output, Buffer.concat([decipher.update(data.subarray(end + 28)), decipher.final()]));
}
