// Exercise the shipping editor and theme in a visible WKWebView.
const checks = [];
function check(condition, label) {
  if (!condition) throw Error(label);
  checks.push(label);
}
await SimaSettings.execute('theme.tana');
const host = document.createElement('div');
host.style.cssText = 'position:fixed;inset:0;z-index:1000;background:white';
document.body.append(host);
const title = '# 对自己的几点要求 #lifelog';
const tag = '#lifelog';
const editor = SimaEditor.create(host, {text:title, path:'caret.md'});
try {
  for (const backward of [false, true]) {
    editor.setText(title);
    const heading = host.querySelector('h1'), node = heading.firstChild;
    const start = node.data.indexOf(tag), end = start + tag.length;
    getSelection().setBaseAndExtent(node, backward ? end : start, node, backward ? start : end);
    heading.click();
    let field = host.querySelector('textarea');
    const mirror = host.querySelector('.sima-text-mirror');
    check(getComputedStyle(mirror).fontFamily === getComputedStyle(field).fontFamily,
      '标题显示层与原生选区使用相同字体');
    for (let i = 0; i < 3; i++) {
      field = host.querySelector('textarea');
      check(field.selectionStart === title.indexOf(tag) && field.selectionEnd === title.length &&
        (field.selectionDirection === 'backward') === backward, '切换模式保留标签选区及方向');
      if (i < 2) editor.action('view.source');
    }
    field.setRangeText('新标签', field.selectionStart, field.selectionEnd, 'end');
    field.dispatchEvent(new InputEvent('input', {bubbles:true, inputType:'insertText', data:'新标签'}));
    check(editor.getText() === title.replace(tag, '新标签'), '替换整个标签，不遗漏末尾字母');
  }
  for (const after of [false, true]) {
    editor.setText(title);
    const heading = host.querySelector('h1'), node = heading.firstChild;
    const glyph = document.createRange();
    glyph.setStart(node, node.length - 1);
    glyph.setEnd(node, node.length);
    const rect = glyph.getBoundingClientRect();
    getSelection().removeAllRanges();
    heading.dispatchEvent(new MouseEvent('click', {bubbles:true,
      clientX:rect.left + rect.width * (after ? .85 : .15), clientY:rect.top + rect.height / 2}));
    const field = host.querySelector('textarea'), at = after ? title.length : title.length - 1;
    check(field.selectionStart === at && field.selectionEnd === at, '点击末字母两侧定位到对应插入点');
    field.setRangeText('|', field.selectionStart, field.selectionEnd, 'end');
    field.dispatchEvent(new InputEvent('input', {bubbles:true, inputType:'insertText', data:'|'}));
    check(editor.getText() === title.slice(0, at) + '|' + title.slice(at), '文字插入到点击的字符边界');
  }
  editor.setText('前文😀 **标签** 后文');
  const strong = host.querySelector('strong');
  getSelection().setBaseAndExtent(strong, 0, strong, strong.childNodes.length);
  strong.click();
  const field = host.querySelector('textarea');
  check(field.value.slice(field.selectionStart, field.selectionEnd) === '标签',
    '行内格式元素边界排除 Markdown 标记和后文');
  const page = Array.from({length:100}, (_, i) =>
    '第 ' + i + ' 节\n\n' + Array.from({length:8}, (_, j) =>
      '- **要点** ' + i + '/' + j + '，此处可以编辑。').join('\n')).join('\n\n');
  editor.setText(page);
  const viewport = host.querySelector('.sima-editor');
  for (const [section, search] of [[45, false], [60, false], [82, true]]) {
    const label = section + '/6';
    const at = editor.getText().indexOf(label);
    if (search) editor.showSearchResult([{start:at, length:label.length}], {start:at, length:label.length});
    const item = [...host.querySelectorAll('li')].find(li => li.textContent.includes(' ' + label + '，'));
    const walker = document.createTreeWalker(item, NodeFilter.SHOW_TEXT);
    while (walker.nextNode() && !walker.currentNode.data.includes(label)) {}
    const node = walker.currentNode, offset = node.data.indexOf(label);
    const glyph = document.createRange();
    glyph.setStart(node, offset);
    glyph.setEnd(node, offset + 1);
    viewport.scrollTop += glyph.getBoundingClientRect().top - viewport.getBoundingClientRect().top - 180;
    const rect = glyph.getBoundingClientRect();
    const click = {bubbles:true, cancelable:true, clientX:rect.left + 1, clientY:rect.top + rect.height / 2};
    getSelection().removeAllRanges();
    const target = document.elementFromPoint(click.clientX, click.clientY);
    target.dispatchEvent(new MouseEvent('mousedown', click));
    viewport.focus({preventScroll:true});
    target.dispatchEvent(new MouseEvent('mouseup', click));
    target.dispatchEvent(new MouseEvent('click', click));
    await new Promise(resolve => setTimeout(resolve, 60));
    const input = host.querySelector('.sima-block-input');
    check(input && document.activeElement === input && editor.getState().selection.head === at,
      '滚动后点击第 ' + section + ' 节进入对应字符');
    const mirror = host.querySelector('.sima-text-mirror');
    const nodes = document.createTreeWalker(mirror, NodeFilter.SHOW_TEXT);
    let local = input.selectionStart;
    while (nodes.nextNode() && local >= nodes.currentNode.length) local -= nodes.currentNode.length;
    glyph.setStart(nodes.currentNode, local);
    glyph.collapse(true);
    check(Math.abs(glyph.getBoundingClientRect().top - rect.top) <= 2,
      '第 ' + section + ' 节的点击行保持在原来的屏幕位置');
    input.setRangeText('字', input.selectionStart, input.selectionEnd, 'end');
    input.dispatchEvent(new InputEvent('input', {bubbles:true, inputType:'insertText', data:'字'}));
    check(editor.getText().slice(at, at + 1 + label.length) === '字' + label, '在长列表的点击位置输入');
  }
  editor.setText('第一行第二行\n\n另一段');
  editor.setState({selection:{anchor:3}});
  editor.focus();
  const current=()=>host.querySelector('textarea.cm-content');
  const press=(key,mods={})=>current().dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true,...mods}));
  current().setRangeText('\n',3,3,'end');
  current().dispatchEvent(new InputEvent('input',{bubbles:true,inputType:'insertLineBreak'}));
  current().setSelectionRange(5,5);
  press('a',{ctrlKey:true});
  check(current().selectionStart===4 && current().selectionEnd===4,'Control-A 到当前行首');
  press('e',{ctrlKey:true});
  check(current().selectionStart===7,'Control-E 到当前行尾');
  check(press('z',{ctrlKey:true}),'Control-Z 不触发 Command-Z');
  editor.setState({selection:{anchor:10}});
  check(host.querySelector('p br') && editor.getText()==='第一行\n第二行\n\n另一段','转到另一段后保留单次回车');
  editor.focus();
  press('a',{metaKey:true});
  check(current().selectionStart===0 && current().selectionEnd===editor.getText().length,'Command-A 选择全文');
  current().setSelectionRange(4,7);
  editor.action('format.highlight',{color:'#a9daff'});
  check(editor.getText().includes('#a9daff') && host.querySelector('.sima-token-mark'),'高亮保存颜色并在编辑时显示');
  editor.action('format.highlight',{color:'#ffc58b',applyOnly:true});
  check(editor.getText().includes('#ffc58b') && !editor.getText().includes('#a9daff'),'选区换色不嵌套');
  editor.action('format.unhighlight');
  check(editor.getText()==='第一行\n第二行\n\n另一段','取消高亮还原正文');
  return {checks};
} finally {
  editor.destroy();
  host.remove();
}
