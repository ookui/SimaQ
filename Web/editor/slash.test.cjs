const test = require('node:test');
const assert = require('node:assert/strict');
require('../menu-language.js');
const {tokenAt,matches,placement} = require('./slash.js');

const ids = query => matches(query).map(item => item.id);
const token = (str, at=str.length) => tokenAt(str,at,at);

test('only a slash at the current insertion point starts a command', () => {
  assert.equal(token('/'), '/');
  assert.equal(token('😀前文 /AI后文', '😀前文 /AI'.length), '/AI');
  assert.equal(token('前文\n /temp'), '/temp');
  assert.equal(token('说明：/範本'), '/範本');
  assert.equal(token('- [ ] /h2'), '/h2');
  assert.equal(token('第一行\r\n/写作'), '/写作');
  assert.equal(tokenAt('/ai',1,3), null);
  assert.equal(token('/ai',0), null);
});

test('literal slashes, inline code and completed tokens remain ordinary text', () => {
  for (const str of ['1/2','2026/12','https:/','https://','https://example.com/ai',
    '~/temp','../ai','/Users/me/ai','[title](/ai','\\/ai','//','/ai ','/ai!','/temp/','foo/ai',
    '`code /ai','`` `code /ai','/ai\n']) {
    assert.equal(token(str),null,str);
  }
  assert.equal(token('`code` /ai'),'/ai');
  assert.equal(token('`` `code` `` /ai'),'/ai');
  assert.equal(token('\\` /ai'),'/ai');
});

test('prefix filtering supports localized labels, aliases and pinyin initials', () => {
  assert.deepEqual(ids('').slice(0,2), ['ai','template.insert']);
  assert.equal(new Set(ids('')).size,ids('').length);
  for (const q of ['AI','ai','Ai','寫作','写作','ai写','xz','ＡＩ']) assert.deepEqual(ids(q),['ai'],q);
  for (const q of ['temp','Temp','template','mb','模板','範本','插入模板','InsertTemp']) {
    assert.deepEqual(ids(q),['template.insert'],q);
  }
  for (const q of ['h2','bt2','標題2','Heading2']) assert.deepEqual(ids(q),['paragraph.h2'],q);
  assert.equal(ids('h').length,6);
  assert.deepEqual(ids('t'), ['template.insert','table.insert','paragraph.task','paragraph.mermaid','paragraph.toc']);
  assert.deepEqual(ids('bg'),['table.insert']);
  assert.deepEqual(ids('lj'),['edit.link']);
  assert.deepEqual(ids('rwlb'),['paragraph.task']);
  assert.deepEqual(ids('引用'),['paragraph.quote']);
  assert.deepEqual(ids('plate'),[]);
  assert.deepEqual(ids('Users'),[]);
});

test('menu stays in its pane and flips above the caret near the bottom', () => {
  const view = {left:310,right:950,top:74,bottom:790};
  const below = placement(view,{left:453,top:97,bottom:121},288,314);
  assert.deepEqual(below,{left:453,top:127,height:314});
  const above = placement(view,{left:910,top:727,bottom:751},288,314);
  assert.deepEqual(above,{left:656,top:407,height:314});
  const small = placement({...view,bottom:310},{left:310,top:180,bottom:204},288,314);
  assert.ok(small.height > 0 && small.top >= view.top && small.top+small.height <= 310);
  assert.ok(small.top+small.height < 180 || small.top > 204);
});

test('each displayed shortcut selects a registered command with a translated title', () => {
  require('../settings.js');
  const labels = new Map(global.SimaSettings.commands.map(c => [c.id,c.label]));
  for (const {id,label,key} of matches('')) {
    assert.equal(ids(key)[0],id,key);
    if (id !== 'ai') assert.equal(labels.get(id),label);
    assert.doesNotMatch(global.SimaMenuLanguage.translate(label,'en'),/\p{Script=Han}/u,label);
  }
});
