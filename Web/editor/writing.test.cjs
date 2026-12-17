const test = require('node:test');
const assert = require('node:assert/strict');
require('./render.js');
const {contextFor,replacement}=require('./writing.js');
function contexts(text,at,len=0) {
  const target={text,from:at,to:at+len}, blocks=global.SimaRender.parse(text);
  return Object.fromEntries(['none','nearby','article'].map(scope=>[scope,contextFor(target,scope,blocks)]));
}
test('nearby captures at most two blocks either side, selection only sent separately',()=>{
  const text='---\r\nowner: metadata\r\n---\r\n\r\n# Title\r\n\r\nA\r\n\r\nB\r\n\r\nStart😀end\r\n\r\nC\r\n\r\nD\r\n\r\nMore';
  const {none,nearby,article}=contexts(text,text.indexOf('😀'),2);
  assert.equal(none,'');
  assert.equal(nearby,'A\r\n\r\nB\r\n\r\nStart⟦SimaQ⟧end\r\n\r\nC\r\n\r\nD');
  assert.equal(article,text.slice(text.indexOf('\r\n\r\n#')).replace('😀','⟦SimaQ⟧'));
});
test('context excludes the selected blocks, even across multiple paragraphs',()=>{
  const text='A\n\nB\n\nC\n\nD\n\nE\n\nF\n\nG\n\nH';
  assert.equal(contexts(text,9,4).nearby,'B\n\nC\n\n⟦SimaQ⟧\n\nF\n\nG');
  assert.equal(contexts(text,0,text.length).article,'');
  assert.equal(contexts('',0).nearby,'');
});
test('long paragraphs are bounded around the insertion point without breaking surrogate pairs',()=>{
  const side='a'.repeat(2999), left='Z😀'+side, right=side+'😀Y';
  const ctx=contexts(left+right,left.length);
  assert.equal(ctx.nearby,side+'⟦SimaQ⟧'+side);
  assert.equal(ctx.article,left+'⟦SimaQ⟧'+right);
});
test('rewrites keep selection margins and inserts keep intentional indentation',()=>{
  assert.equal(replacement('  旧文\n\n','新文'),'  新文\n\n');
  assert.equal(replacement('','  - 嵌套列表'),'  - 嵌套列表');
});
