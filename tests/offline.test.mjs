import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { validatePost } from '../src/lib.mjs';
import { contentDigest, preparedAttachment, cloudDuePosts } from '../src/offline-lib.mjs';

const post = validatePost({
  id: 'offline-test-01', status: 'approved', publish_at: '2026-11-20T10:00:00+03:00',
  text: 'Готовим фото дома заранее, публикуем после согласования.', image: 'house.jpg',
});
const staged = {
  ...post, photo_attachment: 'photo-211038294_457240967',
  staged_image_sha256: 'a'.repeat(64), staged_content_sha256: contentDigest(post),
};

test('staged group photo accepted only with unchanged content', () => {
  assert.equal(preparedAttachment(staged).ready, true);
  assert.equal(preparedAttachment({ ...staged, text: 'Текст изменили после подтверждения' }).ready, false);
  assert.equal(preparedAttachment({ ...staged, photo_attachment: 'photo-123_457240967' }).ready, false);
  assert.equal(preparedAttachment({ ...staged, staged_image_sha256: null }).ready, false);
});

test('the cloud queue uses actual UTC instant, not the machine timezone', () => {
  const future = { ...post, publish_at: '2026-11-20T10:15:00+03:00', publishedAt: new Date('2026-11-20T07:15:00Z') };
  assert.deepEqual(cloudDuePosts([future, post], new Date('2026-11-20T07:10:00Z')).map(x => x.id), [post.id]);
});

test('an unfinished approved photo cannot block later due posts', () => {
  const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
  const publisher = fs.readFileSync(path.join(root, 'src/offline-publish.mjs'), 'utf8');
  assert.match(publisher, /if \(!prepared\.ready\) \{[\s\S]*?continue;\s*\}/);
});
test('photo staging supports a single approved post without touching unrelated interrupted uploads', () => {
  const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
  const stage = fs.readFileSync(path.join(root, 'src/offline-stage.mjs'), 'utf8');
  assert.match(stage, /const onlyPostId = arg\('--post-id', null\)/);
  assert.match(stage, /onlyPostId === null \|\| x\.post\.id === onlyPostId/);
  assert.match(stage, /x\.post\.status === 'approved'/);
});

test('background photo staging skips unresolved prior uploads without reuploading', () => {
  const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
  const staging = fs.readFileSync(path.join(root, 'src/offline-stage.mjs'), 'utf8');
  const start = staging.indexOf('} else if (state) {');
  assert.ok(start > 0, 'there must be an explicit branch for existing upload state');
  const branch = staging.slice(start, staging.indexOf('} else {', start + 1));
  assert.ok(branch.includes('console.warn('), 'warn on ambiguous state');
  assert.ok(branch.includes('continue;'), 'skip this item without blocking later posts');
  assert.ok(!branch.includes('runUploader('), 'never upload an attempted photo a second time');
});
