// Synthetic keyboard/context-menu events in the shipping WKWebView. No model requests.
const checks = [], delay = () => new Promise(r => setTimeout(r, 20));
function check(value, label) { if (!value) throw Error(label); checks.push(label); }
async function wait(fn, label) {
  for (let i = 0; i < 150; i++) { if (fn()) return; await delay(); }
  throw Error(label);
}
const path = '__写作_' + Date.now() + '.md';
const left = '---\nprivate: 隐藏资料\n---\n\n# 开头\n\n成本😀与价格\n';
const right = '\n销量变化。\n\n原句，**原句**。';
const original = left + right;
const create = SimaEditor.create, nativeRPC = window.rpc;
const initialProvider = SimaSettings.settings.writingProvider;
const available = {codex:true,gemini:true,claude:false};
let editor, host, menu, request, cancelled, copiedLogin, aiMenu = [];
await rpc('newFile', {path, text:original});
SimaEditor.create = (node, options) => {
  const instance = create(node, options);
  if (options.path === path) { editor = instance; host = node; }
  return instance;
};
try { await SimaShell.event('openPath', {path, newTab:true}); }
finally { SimaEditor.create = create; }

window.rpc = (method, args) => {
  if (method === 'menus') aiMenu = args.commands.filter(c => c.group === 'AI');
  if (method === 'writingLoginCommand') return Promise.resolve('test-login-' + args.provider);
  if (method === 'copyText') { copiedLogin=args.text; return Promise.resolve(true); }
  if (method === 'writingAvailability') return Promise.resolve({...available});
  if (method === 'prepareContextMenu') { menu = args; return Promise.resolve(true); }
  if (method === 'writingCancel') { cancelled = args.id; return Promise.resolve(true); }
  if (method === 'writingGenerate') return new Promise((resolve, reject) => { request = {args,resolve,reject}; });
  return nativeRPC(method, args);
};
const field = () => host.querySelector('textarea.cm-content');
const list = () => document.querySelector('.sima-slash-menu[role=listbox]:not([hidden])');
const dialog = () => document.querySelector('.sq-writing');
const provider = () => dialog()?.querySelector('select[name=provider]');
const menuCommand = id => SimaShell.event('command', {id});
const checked = name => aiMenu.filter(c => c.checked).map(c => c.id).join() === 'ai.provider.' + name;
const key = name => field().dispatchEvent(new KeyboardEvent('keydown', {key:name,bubbles:true,cancelable:true}));
function type(chars) {
  for (const data of chars) {
    const t = field(), init = {bubbles:true,inputType:'insertText',data};
    t.dispatchEvent(new InputEvent('beforeinput', init));
    t.setRangeText(data, t.selectionStart, t.selectionEnd, 'end');
    t.dispatchEvent(new InputEvent('input', init));
  }
}
async function command(query, id) {
  editor.locate(left.length);
  type('/' + query);
  await wait(() => list()?.querySelector('[role=option]')?.dataset.command === id, '未筛选到 ' + id);
  key('Enter');
}
async function rewrite(node) {
  menu = null;
  const r = node.getBoundingClientRect();
  const event = new MouseEvent('contextmenu', {bubbles:true,cancelable:true,button:2,
    clientX:r.left+r.width/2, clientY:r.top+r.height/2});
  node.dispatchEvent(event);
  await wait(() => menu, '未收到扩展菜单');
  const index = menu.items.findIndex(item => item.title === SimaSettings.menuText('AI 修改'));
  check(index >= 0 && !event.defaultPrevented, '系统右键菜单保留原有操作并提供 AI 修改');
  await SimaShell.event('contextMenuAction', {token:menu.token,index});
  await wait(dialog, '未打开修改框');
}
async function generate(scope) {
  await wait(dialog, '未打开写作框');
  const d = dialog(), select = d.querySelector('select[name=scope]');
  if (scope) { select.value = scope; select.dispatchEvent(new Event('change',{bubbles:true})); }
  const prompt = d.querySelector('textarea[name=instruction]');
  prompt.value = '写一句话';
  prompt.dispatchEvent(new Event('input',{bubbles:true}));
  await wait(() => d.querySelector('[data-answer=generate]:enabled'), '无法提交写作请求');
  request = null;
  d.querySelector('[data-answer=generate]').click();
  await wait(() => request, '未提交写作请求');
  return request.args;
}
try {
  const tools=await nativeRPC('writingAvailability',{});
  check(Object.keys(available).every(key=>typeof tools[key]==='boolean'),'原生层逐项返回命令行工具检测结果');
  await menuCommand('ai.settings');
  const picker=document.querySelector('[data-writing-provider]');
  const missing=document.querySelector('[data-tool=claude]');
  await wait(()=>missing?.textContent.includes(SimaSettings.menuText('未检测到')),'设置未显示缺失的工具');
  check(picker?.value==='codex' && document.querySelectorAll('[data-tool]').length===3,
    'AI 菜单直达设置，显示三项工具及所选服务');
  const loginButton=id=>document.querySelector('[data-tool='+id+']').closest('.sq-setting-row').querySelector('button');
  check(loginButton('claude').hidden && !loginButton('gemini').hidden,'仅为检测到的服务提供登录命令');
  loginButton('gemini').click();
  await wait(()=>copiedLogin==='test-login-gemini','复制登录命令没有对应所选服务');
  picker.value='gemini';
  picker.dispatchEvent(new Event('change'));
  await wait(()=>checked('gemini'),'设置修改未同步到菜单');
  await menuCommand('ai.provider.codex');
  check(picker.value==='codex' && checked('codex'),'菜单选择与设置双向同步');
  SimaSettings.close();
  editor.locate(left.length);
  type('/AI');
  await new Promise(r=>setTimeout(r,1350));
  check((await rpc('read',{path})).text===original, '停留在命令菜单时不会把临时命令写入文件');
  key('Enter');
  await wait(() => provider() && !provider().disabled, '写作框缺少可用的 AI 选择器');
  const choices = [...provider().options].map(o => o.value);
  check(initialProvider === 'codex' && provider().value === 'codex' &&
    ['codex','gemini','claude'].every(name => choices.includes(name)),
    '写作框提供三种 AI，默认 Codex');
  const prompt=dialog().querySelector('[name=instruction]');
  prompt.value='保留测试指令';
  await menuCommand('ai.provider.claude');
  await wait(()=>!dialog().querySelector('.writing-unavailable').hidden,'工具缺失时未提供设置提示');
  check(prompt.value==='保留测试指令' && !request,'切换服务保留输入，未提交时不调用 AI');
  available.claude=true;
  await menuCommand('ai.provider.gemini');
  await wait(() => checked('gemini') && provider()?.value === 'gemini', '菜单切换 Gemini 未同步至写作框');
  check(dialog().querySelector('.writing-unavailable').hidden && prompt.value==='保留测试指令','切换到可用服务后清除安装提示');
  check(['write','rewrite','provider.codex','provider.gemini','provider.claude','settings']
    .every(key => aiMenu.some(c => c.id === 'ai.' + key)), 'AI 菜单包含写作、修改、三种 AI 和设置');
  check((await rpc('getPrefs')).writingProvider === 'gemini', '菜单切换 Gemini 后立即保存');
  const insert = await generate();
  await menuCommand('ai.provider.claude');
  check(insert.provider === 'gemini' && provider().disabled && provider().value === 'gemini' &&
    checked('gemini') && (await rpc('getPrefs')).writingProvider === 'gemini', '插入使用 Gemini，生成期间锁定菜单和下拉选择');
  check(insert.mode === 'insert' && insert.scope === 'nearby' && !insert.selection &&
    insert.context.includes('价格') && insert.context.includes('⟦SimaQ⟧') && insert.context.includes('销量') &&
    !insert.context.includes('隐藏资料') && !insert.context.includes('/AI'), '就近取上下文，排除命令及元数据');
  request.resolve('新增一段。');
  await wait(() => !dialog(), '生成后写作框未关闭');
  check(editor.getText() === left + '新增一段。' + right, '内容插入斜杠所在位置');
  await SimaShell.run('file.save');
  check((await rpc('read',{path})).text === editor.getText(), '生成内容写入 Markdown 文件');
  await SimaShell.run('edit.undo');
  check(editor.getText() === original, '一次撤销恢复输入命令前的内容');
  await SimaShell.run('file.save');

  editor.locate(original.lastIndexOf('原句'), 2);
  await rewrite(field());
  check(provider().value === 'gemini' && !provider().disabled, '重新打开修改框沿用 Gemini');
  provider().value = 'claude';
  provider().dispatchEvent(new Event('change',{bubbles:true}));
  await wait(() => checked('claude'), '下拉选择 Claude 后菜单未同步单选');
  check((await rpc('getPrefs')).writingProvider === 'claude', '写作框切换 Claude 后立即保存');
  const edit = await generate('none');
  check(edit.provider === 'claude', '改写使用 Claude');
  check(edit.mode === 'rewrite' && edit.selection === '原句' && !edit.context && edit.scope === 'none',
    '无上下文改写仅提交所选文字和指令');
  request.resolve('替换文字');
  await wait(() => !dialog(), '替换后修改框未关闭');
  check(editor.getText() === original.replace('**原句**','**替换文字**'), '同文多次出现时仅替换所选片段，保留格式');
  await SimaShell.run('edit.undo');
  check(editor.getText() === original, '改写可一次撤销');

  editor.setText(original);
  const strong = host.querySelector('strong');
  getSelection().setBaseAndExtent(strong.firstChild, 2, strong.firstChild, 0);
  await rewrite(strong);
  const all = await generate('article');
  check(all.selection === '原句' && all.scope === 'article' && all.context.includes('# 开头') &&
    all.context.includes('⟦SimaQ⟧') && !all.context.includes('隐藏资料'), '渲染层反向选区可修改，全文上下文排除 YAML');
  request.reject(Error('写作测试错误'));
  await wait(() => dialog()?.querySelector('[data-answer=generate]:enabled'), '生成失败后无法重试');
  check(editor.getText() === original && dialog().querySelector('[name=instruction]').value === '写一句话',
    '生成失败保留原文和输入');
  check(!provider().disabled && provider().value === 'claude', '失败后保留并解锁 AI 选择');
  const retry = await generate('none');
  check(all.provider === 'claude' && retry.provider === 'claude', '重试继续使用 Claude');
  dialog().querySelector('[data-answer=cancel]').click();
  await wait(() => cancelled === retry.id, '未取消指定请求');
  request.resolve('迟到的结果');
  await delay();
  check(editor.getText() === original, '取消后丢弃迟到的生成结果');

  await menuCommand('ai.provider.codex');
  await wait(() => checked('codex'), '菜单未恢复单选 Codex');
  check((await rpc('getPrefs')).writingProvider === initialProvider, '关闭后可从菜单恢复默认 AI');
  for (const [id, mode, selection] of [['ai.write','insert',''], ['ai.rewrite','rewrite','原句']]) {
    const at = selection ? original.lastIndexOf(selection) : left.length;
    editor.locate(at, selection.length);
    const action = menuCommand(id);
    const args = await generate('none');
    check(args.provider === 'codex' && args.mode === mode && args.selection === selection, id + ' 从菜单直达 Codex');
    request.resolve('菜单测试');
    await wait(() => !dialog(), id + ' 未完成生成');
    await action;
    check(editor.getText() === original.slice(0,at) + '菜单测试' + original.slice(at+selection.length), id + ' 使用原光标或选区');
    editor.setText(original);
  }

  getSelection().removeAllRanges();
  document.activeElement?.blur();
  check(!editor.writingTarget(false) && !editor.writingTarget(true),'失去正文焦点时不向旧光标位置写入');
  editor.locate(original.lastIndexOf('原句'),2);
  const afterSelection=editor.writingTarget(false);
  check(afterSelection.from===original.lastIndexOf('原句')+2 && afterSelection.from===afterSelection.to,
    '有选区时写作菜单在选区末尾插入，不覆盖原文');
  await command('ai','ai');
  await generate('none');
  editor.setText('外部修改');
  request.resolve('过期的结果');
  await wait(() => dialog()?.querySelector('textarea[readonly]')?.value === '过期的结果',
    '正文变化后未提供可复制的结果');
  check(editor.getText() === '外部修改', '生成期间文档发生变化时保护新内容');
  dialog()?.querySelector('[data-answer=cancel]')?.click();

  for (const [source, selector, expected, label] of [
    ['![原句](a.png)原句','p','![原句](a.png)新句','图片后的同名正文改写保留图片说明'],
    ['[[原句文档|原句]]说明','a[data-wiki]','[[原句文档|新句]]说明','维基链接改写显示文字保留同名目标']
  ]) {
    editor.setText(source);
    const element=host.querySelector(selector), visible=element.lastChild;
    getSelection().setBaseAndExtent(visible,0,visible,visible.length);
    await rewrite(element);
    const action=await generate('none');
    request.resolve('新句');
    await wait(()=>!dialog(),label);
    check(action.selection==='原句' && editor.getText()===expected,label);
  }

  editor.setText('前文 &amp; 甲乙 &lt; 后文');
  const plain = host.querySelector('p').firstChild;
  const pos = plain.data.indexOf('甲');
  getSelection().setBaseAndExtent(plain,pos,plain,pos+2);
  await rewrite(plain.parentElement);
  check((await generate('none')).selection==='甲乙','渲染后的 HTML 实体不会扩大选区');
  request.resolve('丙丁');
  await wait(()=>!dialog(),'未完成实体选区替换');
  check(editor.getText()==='前文 &amp; 丙丁 &lt; 后文','选区外保留 HTML 实体原文');

  editor.setText('成本 **上升**，收入回落');
  const paragraph=host.querySelector('p'), end=paragraph.querySelector('strong').firstChild;
  getSelection().setBaseAndExtent(paragraph.firstChild,0,end,end.length);
  await rewrite(paragraph);
  check((await generate('none')).selection==='成本 **上升**','跨粗体的完整选区包含配对标记');
  request.resolve('费用增加');
  await wait(()=>!dialog(),'未完成跨格式替换');
  check(editor.getText()==='费用增加，收入回落','替换后无孤立的格式标记');

  const table = '| 甲 | 乙 |\n| --- | --- |\n| 原文 | 邻列 |';
  editor.setText(table);
  editor.locate(table.indexOf('原文')+1);
  const tableInsert=menuCommand('ai.write');
  await generate('none');
  request.resolve('A|B');
  await wait(()=>!dialog(),'表格插入未完成');
  await tableInsert;
  check(editor.getText()===table.replace('原文','原A\\|B文'),'菜单在单元格光标处插入时转义分隔符');
  editor.setText(table);
  editor.locate(table.indexOf('原文'), 2);
  await rewrite(document.activeElement);
  const cell = await generate('none');
  request.resolve('A|B\nC');
  await wait(() => !dialog(), '改写表格单元格后修改框未关闭');
  check(cell.selection === '原文' && editor.getText() === table.replace('原文', 'A\\|B<br>C'),
    '单元格改写处理换行与竖线，保留相邻列');

  editor.setText('');
  editor.locate(0);
  type('/');
  check(list()?.getBoundingClientRect().height>100,'空白文档出现可用菜单');
  list().querySelector('[data-command=ai]').click();
  await wait(dialog,'鼠标点击 AI 未打开写作框');
  check(document.activeElement===dialog().querySelector('[name=instruction]'),'写作框自动聚焦');
  const empty=await generate('none');
  check(!empty.context && !empty.selection && empty.mode==='insert','空白处无上下文时只发送要求');
  request.resolve('开始写作');
  await wait(()=>!dialog(),'未完成纯插入');
  check(editor.getText()==='开始写作','空白文档从首字符插入');

  editor.setText(original);
  editor.action('view.source');
  editor.locate(left.length);
  type('/ai');
  check(!!list(), '全文源码模式提供同一套命令');
  field().dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',isComposing:true,bubbles:true,cancelable:true}));
  check(!!list() && !dialog(), '中文输入法选字期间回车不会接受命令');
  key('Tab');
  await wait(dialog,'Tab 未打开写作框');
  await generate('none');
  editor.locate(0);
  request.resolve('稳定位置');
  await wait(()=>!dialog(),'未完成源码写作');
  check(editor.getText()===left+'稳定位置'+right,'移动光标不改变生成内容的写入位置');
  editor.action('view.source');

  editor.setText(original);
  await command('temp', 'template.insert');
  await wait(() => document.querySelector('.sq-template-preview'), '未打开模板预览');
  const preview = document.querySelector('.sq-template-preview').textContent;
  document.querySelector('.sq-backdrop .sq-dialog-footer .sq-primary').click();
  await wait(() => editor.getText() === left + preview + right, '模板未准确插入');
  check(!!preview && !preview.includes('{{cursor}}'), '模板命令复用变量展开并插入完整预览内容');
  editor.setText(original);
  await command('h2', 'paragraph.h2');
  await wait(() => editor.getText() === left + '## ' + right, '二级标题未应用到当前段落');

  for (const [prefix, suffix] of [['https:', ''], ['目录', ''], ['```sh\n', '\n```'], ['---\nkey: ', '\n---']]) {
    editor.setText(prefix + suffix);
    editor.locate(prefix.length);
    type('/');
    check(!list() && editor.getText() === prefix + '/' + suffix, '保留普通斜杠 ' + prefix.trim());
  }
  editor.setText(original);
  editor.locate(left.length);
  type('/');
  await wait(list, '单独输入斜杠未打开命令菜单');
  key('ArrowDown');
  check(document.activeElement === field() && editor.getText() === left + '/' + right, '选择命令保留输入焦点和原文');
  key('Escape');
  check(!list() && editor.getText() === left + '/' + right, 'Esc 关闭菜单并保留普通斜杠');
  await SimaShell.run('edit.undo');
  await SimaShell.run('file.save');
} finally {
  dialog()?.querySelector('[data-answer=cancel]')?.click();
  window.rpc = nativeRPC;
  if (SimaSettings.settings.writingProvider !== initialProvider) {
    await menuCommand('ai.provider.' + initialProvider);
  }
}
return {checks};
