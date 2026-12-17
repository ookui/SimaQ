/* The textarea keeps focus, selection and IME ownership while the list is open. */
(function (global) {
  'use strict';
  const commands = [
    ['ai', 'AI 写作', 'ai', 'write writing 写作 寫作 续写 續寫 改写 改寫 xz xx gx'],
    ['template.insert', '插入模板…', 'temp', 'template 模板 範本 mb fb crmb'],
    ['table.insert', '插入表格…', 'table', '表格 bg crbg'],
    ['edit.link', '插入链接…', 'link', '链接 連結 lj crlj'],
    ...[1,2,3,4,5,6].map(n => ['paragraph.h'+n, '标题 '+n, 'h'+n, 'bt'+n]),
    ['paragraph.bullet', '无序列表', 'bullet', 'list ul wxlb'],
    ['paragraph.ordered', '有序列表', 'ordered', 'number ol yxlb'],
    ['paragraph.task', '任务列表', 'task', 'todo check rwlb dbsx 待办 待辦'],
    ['paragraph.quote', '引用', 'quote', 'blockquote yy'],
    ['paragraph.code', '代码块', 'code', 'dmk cxm'],
    ['paragraph.math', 'LaTeX 独立公式', 'math', 'latex equation 公式 gs dlgs'],
    ['paragraph.mermaid', 'Mermaid 图表', 'mermaid', 'diagram 图表 圖表 tb'],
    ['paragraph.toc', '目录', 'toc', 'contents ml'],
  ].map(([id,label,key,aliases]) => ({id,label,key,aliases:aliases.split(' ')}));

  const normalize = s => s.normalize('NFKC').replace(/\s/g,'').toLowerCase();
  function matches(query) {
    const q = normalize(query);
    if (!q) return commands;
    const translate = global.SimaMenuLanguage.translate;
    return commands.filter(({key,label,aliases}) =>
      [key, label, translate(label,'zh-Hant'), translate(label,'en'), ...aliases]
        .some(name => normalize(name).startsWith(q)));
  }

  function tokenAt(value, start, end) {
    if (start !== end) return null;
    const line = value.slice(value.lastIndexOf('\n',start-1)+1, start);
    // A slash in a URL, relative path, date, fraction or inline code is literal.
    const token = /(?:^|[\s。，、！？；：…“‘（【])(\/[\p{L}\d]{0,32})$/u.exec(line)?.[1];
    if (!token) return null;
    let ticks = 0;
    for (const [mark] of line.matchAll(/\\.|`+/g)) {
      if (mark[0] === '`') ticks = !ticks ? mark.length : ticks === mark.length ? 0 : ticks;
    }
    return ticks ? null : token;
  }

  function placement(view, caret, width, height) {
    const margin = 6;
    const below = view.bottom - caret.bottom - 2*margin, above = caret.top - view.top - 2*margin;
    const up = below < Math.min(height,180) && above > below;
    const available = Math.min(height, Math.max(0, up ? above : below));
    const left = Math.max(view.left+margin, Math.min(caret.left,view.right-width-margin));
    return {left, top:up ? caret.top-margin-available : caret.bottom+margin, height:available};
  }

  const icons = {
    ai:'M10 4Q11 12 18 13Q11 14 10 22Q9 14 2 13Q9 12 10 4Z M19 2v6 M16 5h6',
    temp:'M4 3h16v18H4z M4 9h16 M10 9v12',
    table:'M3 4h18v16H3z M3 9h18 M3 14h18 M9 9v11 M15 9v11',
    link:'M9 15l6-6 M8 11l-3 3a4 4 0 0 0 6 6l3-3 M16 13l3-3a4 4 0 0 0-6-6l-3 3',
    bullet:'M9 5h12 M9 12h12 M9 19h12 M3 5h1 M3 12h1 M3 19h1',
    ordered:'M10 7h11 M10 17h11 M3 5l2-1v6 M3 15a2 2 0 0 1 4 0l-4 5h4',
    task:'M4 3h16v18H4z M8 12l3 3 5-6',
    quote:'M4 11h6v6H4v-6q0-4 5-5 M14 11h6v6h-6v-6q0-4 5-5',
    code:'M7 7l-5 5 5 5 M17 7l5 5-5 5 M14 4l-4 16',
    math:'M19 7V4H5l8 8-8 8h14v-3',
    mermaid:'M9 2h6v5H9z M12 7v5 M5 16v-4h14v4 M2 16h6v5H2z M16 16h6v5h-6z',
    toc:'M3 5h17 M8 10h12 M8 15h12 M3 20h17',
  };
  function rowFor({id,label,key},index) {
    const row = document.createElement('div');
    row.setAttribute('role','option');
    row.setAttribute('aria-selected','false');
    row.dataset.command = id;
    row.id = 'sima-slash-item-'+index;
    const icon = document.createElement('span'), title = document.createElement('span'), hint = document.createElement('kbd');
    icon.setAttribute('aria-hidden','true');
    if (icons[key]) icon.innerHTML = '<svg class="sq-svg" viewBox="0 0 24 24"><path d="'+icons[key]+'"/></svg>';
    else icon.textContent = key.toUpperCase();
    title.textContent = global.SimaSettings.menuText(label).replace(/…$/,'');
    hint.textContent = '/'+key;
    row.append(icon,title,hint);
    return row;
  }

  function create({viewport,onChoose,onVisibility}) {
    let menu, field, listeners, token, offset, caret, scrollTop, selected;
    function close() {
      if (!menu) return;
      const visible = !menu.hidden;
      listeners.abort();
      menu.remove();
      field.removeAttribute('aria-controls');
      field.removeAttribute('aria-activedescendant');
      menu = field = listeners = null;
      if (visible) onVisibility?.(false);
    }
    function select(index, scroll) {
      menu.children[selected]?.setAttribute('aria-selected','false');
      const row = menu.children[index];
      selected = index;
      row.setAttribute('aria-selected','true');
      field.setAttribute('aria-activedescendant',row.id);
      if (scroll) row.scrollIntoView({block:'nearest'});
    }
    function valid() {
      return document.activeElement === field && field.selectionStart === offset+token.length &&
        field.selectionEnd === field.selectionStart && field.value.slice(offset,field.selectionStart) === token;
    }
    function choose(row) {
      const id = row?.dataset.command;
      const apply = id && valid();
      close();
      if (apply) onChoose(id,token);
    }
    function position() {
      if (!menu || menu.hidden) return;
      const view = viewport.getBoundingClientRect(), dy = scrollTop-viewport.scrollTop;
      const rect = {left:caret.left, top:caret.top+dy, bottom:caret.bottom+dy};
      if (rect.bottom <= view.top || rect.top >= view.bottom) return close();
      menu.style.width = Math.min(288,view.width-12)+'px';
      const pos = placement(view,rect,menu.offsetWidth,Math.min(314,menu.scrollHeight+2));
      menu.style.left = pos.left+'px';
      menu.style.top = pos.top+'px';
      menu.style.maxHeight = pos.height+'px';
    }
    function open(input,start) {
      field = input;
      offset = start;
      listeners = new AbortController();
      const {signal} = listeners;
      menu = document.createElement('div');
      menu.hidden = true;
      menu.id = 'sima-slash-menu';
      menu.className = 'sima-slash-menu';
      menu.setAttribute('role','listbox');
      menu.setAttribute('aria-label',global.SimaSettings.menuText('命令'));
      field.setAttribute('aria-controls',menu.id);
      document.body.append(menu);
      menu.onmousedown = e => e.preventDefault();
      menu.onpointermove = e => {
        const row = e.target.closest('[role=option]');
        if (row && row !== menu.children[selected]) select([...menu.children].indexOf(row),false);
      };
      menu.onclick = e => choose(e.target.closest('[role=option]'));
      document.addEventListener('pointerdown',e => {if (!menu.contains(e.target)) close();}, {capture:true,signal});
      field.addEventListener('blur',close,{signal});
      viewport.addEventListener('scroll',position,{passive:true,signal});
      global.addEventListener('blur',close,{signal});
      global.addEventListener('resize',close,{signal});
    }
    function update(input,rect,allowOpen) {
      if (!menu && !allowOpen) return;
      if (!input || input !== document.activeElement || !rect) return close();
      const next = tokenAt(input.value,input.selectionStart,input.selectionEnd);
      if (!next) return close();
      const start = input.selectionStart-next.length;
      if (menu && (field !== input || start !== offset)) return close();
      if (!menu) open(input,start);
      token = next;
      caret = rect;
      scrollTop = viewport.scrollTop;
      const items = matches(token.slice(1));
      // Hide misses but keep tracking this slash so Backspace can restore matches.
      if (menu.hidden !== (items.length === 0)) {
        menu.hidden = !items.length;
        onVisibility?.(!menu.hidden);
      }
      menu.replaceChildren(...items.map(rowFor));
      if (!items.length) return field.removeAttribute('aria-activedescendant');
      menu.scrollTop = 0;
      select(0,false);
      position();
    }
    function keydown(e) {
      if (!menu || e.isComposing || e.keyCode === 229 || e.defaultPrevented) return false;
      const key = e.key;
      if (!valid() || e.metaKey || e.ctrlKey || e.altKey ||
          ['ArrowLeft','ArrowRight','Home','End','PageUp','PageDown','Delete'].includes(key)) {
        close();
        return false;
      }
      if (!['ArrowUp','ArrowDown','Enter','Tab','Escape'].includes(key)) return false;
      if (menu.hidden || e.shiftKey) {close(); return false;}
      e.preventDefault();
      e.stopPropagation();
      if (key === 'Escape') close();
      else if (key === 'Enter' || key === 'Tab') choose(menu.children[selected]);
      else {
        const count = menu.children.length;
        select((selected+(key==='ArrowDown'?1:-1)+count)%count,true);
      }
      return true;
    }
    const canOpen = input => tokenAt(input.value,input.selectionStart,input.selectionEnd)==='/';
    return {canOpen,update,keydown,close,destroy:close,get open(){return !!menu;}};
  }
  global.SimaSlash = {create};
  if (typeof module !== 'undefined') module.exports = {tokenAt,matches,placement};
})(globalThis);
