/* The dialog captures a Markdown range once. Only the requested material crosses the native bridge. */
(function (global) {
  'use strict';
  const marker = '⟦SimaQ⟧';
  const sideLimit = 3000;

  function contextFor({text,from,to}, scope, blocks) {
    if (scope === 'none') return '';
    const bodyStart = blocks[0]?.type === 'yaml' ? blocks[0].end : 0;
    let left = bodyStart, right = text.length;
    if (scope === 'nearby') {
      // Include the current block and at most two Markdown blocks on each side.
      // Unlike viewport coordinates this also works in source view and after zoom.
      let previous, next, count = 0;
      for (const b of blocks) {
        if (b.type === 'yaml') continue;
        if (b.end < from) {
          left = previous ?? b.start;
          previous = b.start;
        }
        if (b.start > to) {
          next = b.end;
          if (++count === 2) break;
        }
      }
      left = Math.max(left, from - sideLimit);
      right = Math.min(next ?? right, to + sideLimit);
      if (/[\uDC00-\uDFFF]/.test(text.charAt(left))) left++;
      if (/[\uDC00-\uDFFF]/.test(text.charAt(right))) right--;
    }
    const before = text.slice(left,from), after = text.slice(Math.max(bodyStart,to),right);
    if (!before.trim() && !after.trim()) return '';
    return before + marker + after;
  }

  function replacement(original, generated) {
    if (!original) return generated;
    // Preserve whitespace selected along with the sentence, including paragraph breaks.
    return original.match(/^\s*/)[0] + generated.trim() + original.match(/\s*$/)[0];
  }

  function open({target,dialog,dismissPopup,rpc}) {
    const {menuText:tr,effectiveLanguage,writingProviders,settings,execute,refreshCommands} = global.SimaSettings;
    const language = effectiveLanguage();
    const local = (hans,en,hant) => language==='en' ? en : language==='zh-Hant' ? hant : hans;
    const selection = target.text.slice(target.from,target.to);
    const rewrite = !!selection, mode = rewrite ? 'rewrite' : 'insert';
    const blocks = target.parseBlocks();
    const title = tr(rewrite ? 'AI 修改' : 'AI 写作');
    const generateLabel = rewrite
      ? local('生成并替换','Generate & Replace','產生並取代')
      : local('生成并插入','Generate & Insert','產生並插入');
    const shortcuts = rewrite ? [
      [local('润色','Polish','潤飾'),local('保留原意和事实，改善行文和逻辑。','Improve clarity and flow while preserving meaning and facts.','保留原意和事實，改善行文和邏輯。')],
      [local('精简','Shorten','精簡'),local('删掉重复和冗余表达，保留关键数据和限定条件。','Remove repetition. Keep important data and qualifications.','刪除重複和冗餘表達，保留關鍵數據和限定條件。')],
      [local('扩写','Expand','擴寫'),local('把推理过程写清楚，不增加未经证实的事实。','Explain the reasoning in more detail without adding unsupported claims.','把推理過程寫清楚，不增加未經證實的事實。')],
      [local('纠错','Proofread','校對'),local('只修正错别字、语法和标点。','Correct spelling, grammar and punctuation only.','只修正錯別字、文法和標點。')]
    ] : [
      [local('续写','Continue','續寫'),local('沿用前文的语言和风格，续写下一段。','Continue with one paragraph in the same language and style.','沿用前文的語言和風格，續寫下一段。')],
      [local('提炼要点','Summarize','提煉要點'),local('用简洁的列表归纳上下文中的关键事实和结论。','Summarize the key facts and conclusions in a concise list.','用簡潔的清單歸納上下文中的關鍵事實和結論。')],
      [local('列提纲','Outline','列大綱'),local('根据已有内容列出后续写作提纲。','Outline the remaining sections based on the existing text.','根據已有內容列出後續寫作大綱。')]
    ];
    const body =
      '<div class="writing-scope"><label for="writing-scope">'+local('上下文','Context','上下文')+'</label>' +
      '<select id="writing-scope" name="scope">' +
        '<option value="nearby">'+local('附近段落','Nearby paragraphs','附近段落')+'</option>' +
        '<option value="article">'+local('整篇正文','Entire article','整篇正文')+'</option>' +
        '<option value="none">'+local('无上下文','No context','無上下文')+'</option></select>' +
        '<label class="writing-provider" for="writing-provider">'+tr('写作服务')+'</label>' +
        '<select id="writing-provider" name="provider"></select></div>' +
      '<p class="writing-unavailable" role="status" hidden></p>' +
      '<details class="writing-material"><summary></summary><pre></pre></details>' +
      '<p class="writing-hint"></p>' +
      '<label class="writing-prompt">'+local('写作要求','Instructions','寫作要求') +
        '<textarea autofocus name="instruction" rows="4" maxlength="8000"></textarea></label>' +
      '<div class="writing-shortcuts"></div>' +
      '<div role="status" aria-live="polite" class="writing-status"></div>' +
      '<textarea class="writing-result" rows="4" readonly hidden aria-label="'+local('生成结果','Generated text','產生的結果')+'"></textarea>';
    return dialog(title, body, [[tr('取消'),'cancel'],[generateLabel,'generate','primary']], (d,popup) => {
      d.classList.add('sq-writing');
      const q = selector => d.querySelector(selector);
      const input = q('[name=instruction]'), scope = q('[name=scope]'), submit = q('[data-answer=generate]');
      const cancel = q('[data-answer=cancel]'), status = q('.writing-status'), result = q('.writing-result');
      const preview = q('.writing-material'), hint = q('.writing-hint');
      const provider = q('[name=provider]'), warning = q('.writing-unavailable');
      for (const [id,name] of Object.entries(writingProviders)) provider.add(new Option(name,id));
      provider.value=settings.writingProvider;
      const hotkey = document.createElement('kbd');
      hotkey.textContent = '⌘ ↵';
      submit.append(hotkey);
      input.placeholder = rewrite
        ? local('希望怎样修改选中的文字？','How should the selection change?','希望怎樣修改選取的文字？')
        : local('描述要插入的内容、篇幅和语气…','Describe what to insert, its length and tone…','描述要插入的內容、篇幅和語氣…');
      let pending = null, context, limit, available;
      function showAvailability() {
        warning.hidden=available?.[provider.value]!==false;
        if (!warning.hidden) {
          const name=writingProviders[provider.value];
          warning.textContent=local('未检测到 '+name+' 的命令行工具。可切换服务，或在「设置 → AI 写作」查看安装说明。',
            name+' command-line tool not found. Switch providers or see Settings → AI Writing for setup.',
            '未偵測到 '+name+' 的命令列工具。可切換服務，或在「設定 → AI 寫作」查看安裝說明。');
        }
      }
      function syncProvider() {
        provider.value=settings.writingProvider;
        if (!pending && result.hidden) status.textContent=limit;
        showAvailability();
      }
      provider.onchange=()=>execute('ai.provider.'+provider.value);
      document.addEventListener('sima:writing-provider',syncProvider);
      // Re-check on submission in native code in case the tool was just installed.
      rpc('writingAvailability').then(tools=>{available=tools;showAvailability();}).catch(()=>{});
      function update() {
        submit.disabled = !!pending || !!limit || !input.value.trim() || !result.hidden;
      }
      function setScope() {
        context = contextFor(target,scope.value,blocks);
        const count = selection.length + (context ? context.length - marker.length : 0);
        preview.hidden = !count;
        preview.querySelector('summary').textContent = local(
          '查看将发送的笔记内容 · '+count+' 字符', 'Review note text to send · '+count+' characters',
          '檢視將傳送的筆記內容 · '+count+' 字元');
        const box = preview.querySelector('pre');
        box.replaceChildren();
        const pivot = context.indexOf(marker);
        if (pivot >= 0) box.append(context.slice(0,pivot));
        const at = document.createElement('mark');
        at.textContent = selection || local('插入位置','Insertion point','插入位置');
        box.append(at);
        if (pivot >= 0) box.append(context.slice(pivot+marker.length));
        hint.textContent = context
          ? (scope.value==='nearby'
            ? local('附带当前段落及前后各两段，每侧最多 3,000 字符。','Includes this paragraph and two on either side, up to 3,000 characters each way.','附帶目前段落及前後各兩段，每側最多 3,000 字元。')
            : local('附带整篇正文，排除页首 YAML。','Includes the entire article except YAML front matter.','附帶整篇正文，排除頁首 YAML。'))
          : (rewrite ? local('仅发送写作要求和选中文字。','Only the instructions and selected text will be sent.','只傳送寫作要求和選取的文字。')
            : local('仅发送写作要求。','Only the instructions will be sent.','只傳送寫作要求。'));
        limit = selection.length > 60000
          ? local('选区超过 60,000 字符，请缩短选区。','Select up to 60,000 characters.','選取內容超過 60,000 字元，請縮短範圍。')
          : context.length > 100000
            ? local('正文过长，请改选附近段落或无上下文。','Article too long. Choose nearby paragraphs or no context.','正文過長，請改選附近段落或無上下文。') : '';
        status.textContent = limit;
        update();
      }
      preview.ontoggle = () => {
        if (!preview.open) return;
        const mark = q('mark'), pre = q('pre');
        pre.scrollTop += mark.getBoundingClientRect().top-pre.getBoundingClientRect().top-pre.clientHeight/3;
      };
      scope.onchange = setScope;
      input.oninput = update;
      for (const [label,instruction] of shortcuts) {
        const button = document.createElement('button');
        button.textContent = label;
        button.title = instruction;
        button.onclick = () => {
          const custom = input.value.trim();
          if (!custom || shortcuts.some(([,value])=>value===custom)) input.value=instruction;
          else if (!custom.includes(instruction) && custom.length+instruction.length<input.maxLength) {
            input.value=custom+'\n'+instruction;
          }
          update();
          input.focus();
        };
        q('.writing-shortcuts').append(button);
      }
      function busy(value) {
        d.setAttribute('aria-busy',String(value));
        refreshCommands();
        for (const control of d.querySelectorAll('select,[name=instruction],.writing-shortcuts button')) control.disabled=value;
        cancel.textContent = value ? local('停止生成','Stop','停止產生') : tr('取消');
        update();
      }
      popup.cleanup = () => {
        document.removeEventListener('sima:writing-provider',syncProvider);
        refreshCommands();
        if (!pending) return;
        const id=pending;
        pending=null;
        rpc('writingCancel',{id}).catch(()=>{});
      };
      submit.onclick = async () => {
        if (submit.disabled) return;
        if (!target.valid()) {
          status.textContent = tr('笔记已变化，请重新选择写作位置。');
          submit.disabled=true;
          return;
        }
        const id = global.crypto.randomUUID();
        pending=id;
        const service=provider.value, name=writingProviders[service];
        busy(true);
        cancel.focus();
        status.textContent = local(name+' 正在生成…','Generating with '+name+'…',name+' 正在產生…');
        let answer;
        try {
          answer = await rpc('writingGenerate',{id,provider:service,mode,instruction:input.value.trim(),scope:scope.value,selection,context});
          if (pending!==id || !d.isConnected) return;
          if (typeof answer!=='string' || !answer.trim()) throw Error(local('未生成正文，请重试。','No text returned. Try again.','未產生正文，請再試一次。'));
          pending=null;
          target.apply(replacement(selection,answer));
          dismissPopup();
        } catch (error) {
          if (!d.isConnected) return;
          pending=null;
          if (typeof answer==='string' && answer.trim()) {
            status.textContent=local('原文已变化，未写入。可以复制下方结果。','The note changed. Copy the result below to keep it.','原文已變更，未寫入。可以複製下方結果。');
            result.value=answer;
            result.hidden=false;
            cancel.textContent=tr('关闭');
            submit.hidden=true;
            d.setAttribute('aria-busy','false');
            refreshCommands();
            result.focus();
            result.select();
          } else {
            status.textContent=error.message || String(error);
            busy(false);
            input.focus();
          }
        }
      };
      d.addEventListener('keydown',e => {
        if (!e.isComposing && e.keyCode!==229 && e.metaKey && e.key==='Enter') {
          e.preventDefault();
          submit.click();
        }
      });
      setScope();
      preview.open=rewrite;
      refreshCommands();
    });
  }
  global.SimaWriting={open};
  if (typeof module!=='undefined') module.exports={contextFor,replacement};
})(globalThis);
