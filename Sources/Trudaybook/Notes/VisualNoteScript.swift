/// Код выполняется только в изолированном мире редактора. Любая вставка
/// из буфера проходит через текст или локальное графическое вложение.
enum VisualNoteScript {
    static let source = #"""
    const editor = document.getElementById('editor');
    let token = '', prefix = '', originals = new Map(), caret = null, checkUndo = [], checkRedo = [];
    function theme(dark, compact, placeholder) {
        document.documentElement.className = dark ? 'dark' : 'light';
        document.body.classList.toggle('compact', compact);
        editor.dataset.placeholder = placeholder;
        editor.setAttribute('aria-label', placeholder);
    }
    function element(node) { return node?.nodeType === 1 ? node : node?.parentElement; }
    function inside(node) { return node && editor.contains(node); }
    function remember() {
        const selection = getSelection();
        if (selection.rangeCount && inside(selection.anchorNode) && inside(selection.focusNode)) caret = selection.getRangeAt(0).cloneRange();
    }
    document.addEventListener('selectionchange', remember);
    function select(node, end = false) {
        const range = document.createRange(); range.selectNodeContents(node); range.collapse(!end);
        const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range); remember();
    }
    function focusEditor() {
        editor.focus({preventScroll:true});
        if (caret && inside(caret.startContainer) && inside(caret.endContainer)) {
            getSelection().removeAllRanges(); getSelection().addRange(caret);
        } else selectDocument(true);
    }
    function selectDocument(end) {
        // В пустой заметке точка ввода нужна в заголовке, иначе WebKit
        // ставит каретку в родительский блок с другими отступами.
        if (editor.dataset.empty === 'true') select(editor.querySelector('h1,p') || editor);
        else select(editor, end);
    }
    function selectPoint(x,y) {
        const range=document.caretRangeFromPoint(x,y);
        if (range && inside(range.startContainer)) { getSelection().removeAllRanges(); getSelection().addRange(range); remember(); }
    }
    function selectText(text) {
        if (!text) return false;
        const iterator = document.createTreeWalker(editor, NodeFilter.SHOW_TEXT);
        while (iterator.nextNode()) {
            const node = iterator.currentNode, index = node.data.indexOf(text);
            if (index >= 0) {
                const range = document.createRange(); range.setStart(node,index); range.setEnd(node,index+text.length);
                getSelection().removeAllRanges(); getSelection().addRange(range); remember(); return true;
            }
        }
        return false;
    }
    function loadDocument(data, version, editable, selected, end, focus) {
        token = version; prefix = data.prefix; originals = new Map(); caret = null; checkUndo=[]; checkRedo=[];
        editor.replaceChildren(); editor.contentEditable = editable ? 'true' : 'false';
        data.blocks.forEach((block, index) => {
            const wrapper = document.createElement('div'); wrapper.dataset.block = String(index);
            wrapper.innerHTML = block.html;
            wrapper.querySelectorAll('.check').forEach(prepareCheck);
            editor.append(wrapper);
            originals.set(String(index), { html: wrapper.innerHTML, source: block.source });
        });
        // До первого ввода заголовок существует только в редакторе.
        // Пустой Markdown-файл не должен содержать одинокое «#».
        if (!editor.childNodes.length) editor.innerHTML = '<h1><br></h1>';
        editor.dataset.empty = String(!markdown().trim());
        if (focus) { editor.focus({preventScroll:true}); if (!selectText(selected)) selectDocument(end); }
        else if (selected || end) { if (!selectText(selected)) selectDocument(end); }
    }
    function escapeText(text) {
        return text.replaceAll('\u00a0',' ').replaceAll('\u200b','').replace(/[\\`*_[\]<>~]/g, '\\$&');
    }
    function target(value) { return String(value || '').replace(/[\s()<>]/g, c => c==='('?'%28':c===')'?'%29':encodeURIComponent(c)); }
    function imageMarkdown(node) { return '![' + escapeText(node.getAttribute('alt') || node.dataset.alt || '') + '](' + target(node.dataset.image) + ')'; }
    function children(node) { return Array.from(node.childNodes).map(inline).join(''); }
    function inline(node) {
        if (node.nodeType === 3) return escapeText(node.data);
        if (node.nodeType !== 1) return '';
        if (node.dataset.image) return imageMarkdown(node);
        if (node.classList.contains('check')) return '';
        const tag = node.tagName, value = children(node);
        if (tag === 'BR') return '<br>';
        if (tag === 'IMG') return '';
        let formatted=value;
        if (tag === 'B' || tag === 'STRONG' || /bold|[6-9]00/.test(node.style.fontWeight)) formatted=marked('**', formatted);
        if (tag === 'I' || tag === 'EM' || node.style.fontStyle === 'italic') formatted=marked('*', formatted);
        if (['DEL','S','STRIKE'].includes(tag) || node.style.textDecorationLine.includes('line-through')) formatted=marked('~~', formatted);
        if (formatted!==value) return formatted;
        if (tag === 'CODE') {
            const raw = node.textContent, fence = '`'.repeat(1 + Math.max(0,...Array.from(raw.matchAll(/`+/g), m => m[0].length)));
            return fence + (raw.startsWith('`') || raw.endsWith('`') ? ' ' + raw + ' ' : raw) + fence;
        }
        if (tag === 'A') return '[' + value + '](' + target(node.dataset.link || node.getAttribute('href')) + ')';
        if (tag === 'DIV' || tag === 'P') return value === '<br>' ? '<br>' : value + '<br>';
        return value;
    }
    function marked(marker, value) { return value.replace(/^(\s*)(.*?)(\s*)$/s, (_, a, b, c) => b ? a+marker+b+marker+c : value); }
    function clean(text) { return text.replace(/(?:<br>)+$/, '').trim(); }
    function table(node) {
        const rows = Array.from(node.rows), count = Math.max(0,...rows.map(row => row.cells.length));
        if (!count) return '';
        const cell = item => clean(children(item)).replace(/\|/g, '\\|').replace(/\n/g, '<br>');
        const line = row => '| ' + Array.from({length:count}, (_, index) => row.cells[index] ? cell(row.cells[index]) : '').join(' | ') + ' |';
        const header = rows[0], separator = '| ' + Array.from({length:count}, (_, i) => {
            const align = header.cells[i]?.style.textAlign; return align === 'center' ? ':---:' : align === 'right' ? '---:' : '---';
        }).join(' | ') + ' |';
        return [line(header),separator,...rows.slice(1).map(line)].join('\n');
    }
    function list(node, indent = '') {
        let number = Number(node.getAttribute('start') || '1');
        return Array.from(node.children).filter(item => item.tagName === 'LI').map(item => {
            const marker = node.tagName === 'OL' ? (number++)+'. ' : '- ';
            const check = item.querySelector(':scope > .check, :scope > p > .check');
            let head = '', nested = [];
            for (const child of item.childNodes) {
                if (['OL','UL'].includes(child.nodeName)) nested.push(list(child, indent+'    '));
                else head += inline(child);
            }
            return indent + marker + (check ? (check.textContent === '☑' ? '[x] ' : '[ ] ') : '') + clean(head) + (nested.length ? '\n'+nested.join('\n') : '');
        }).join('\n');
    }
    function block(node) {
        if (node.nodeType === 3) return escapeText(node.data);
        if (node.nodeType !== 1) return '';
        const tag = node.tagName;
        if (node.dataset.image) return imageMarkdown(node);
        if (tag === 'TABLE') return table(node);
        if (tag === 'UL' || tag === 'OL') return list(node);
        if (tag === 'HR') return '---';
        if (tag === 'PRE') {
            const value = node.textContent.replace(/\n$/, ''), fence = '`'.repeat(Math.max(3,1+Math.max(0,...Array.from(value.matchAll(/`+/g), m=>m[0].length))));
            return fence + (node.dataset.language || '') + '\n' + value + '\n' + fence;
        }
        if (tag === 'BLOCKQUOTE') return blocks(node).split('\n').map(line=>'> '+line).join('\n');
        if (/^H[1-6]$/.test(tag)) {
            const title = clean(children(node));
            return title ? '#'.repeat(Number(tag[1]))+' '+title : '';
        }
        if (tag === 'DIV' || tag === 'P' || tag === 'MAIN') return blocks(node);
        return inline(node);
    }
    function blocks(node) {
        const result = []; let line = '';
        for (const child of node.childNodes) {
            if (child.nodeType === 1 && /^(DIV|P|H[1-6]|UL|OL|BLOCKQUOTE|PRE|TABLE|HR)$/.test(child.tagName)) {
                if (line) { result.push(clean(line)); line=''; }
                result.push(block(child));
            } else line += inline(child);
        }
        if (line) result.push(clean(line));
        return result.join('\n\n');
    }
    function markdown() {
        const seen = new Set(), result = [];
        let inlineRun = '';
        const flush = () => { if (inlineRun) { result.push({text:clean(inlineRun)+'\n\n', changed:true}); inlineRun=''; } };
        for (const node of editor.childNodes) {
            if (node.nodeType === 3 || (node.nodeType === 1 && !/^(DIV|P|H[1-6]|UL|OL|PRE|TABLE|HR|BLOCKQUOTE)$/.test(node.tagName))) { inlineRun += inline(node); continue; }
            flush();
            const id = node.dataset?.block, original = originals.get(id);
            if (original && !seen.has(id) && node.innerHTML === original.html) { seen.add(id); result.push({text:original.source, changed:false}); }
            else { seen.add(id); const text=block(node).replace(/\n+$/, ''); if (text) result.push({text:text+'\n\n', changed:true}); }
        }
        flush();
        let output=prefix, previousChanged=false;
        for (const part of result) {
            if (output && (part.changed || previousChanged) && !output.endsWith('\n\n')) output += output.endsWith('\n') ? '\n' : '\n\n';
            output += part.text; previousChanged=part.changed;
        }
        return output;
    }
    function changed() {
        remember();
        const text = markdown();
        editor.dataset.empty = String(!text.trim());
        window.webkit.messageHandlers.note.postMessage({token, markdown:text});
    }
    editor.addEventListener('input', () => { checkUndo=[]; checkRedo=[]; changed(); });
    function prepareCheck(check) {
        check.contentEditable='false'; check.setAttribute('role','checkbox'); check.setAttribute('aria-checked',String(check.textContent==='☑')); check.tabIndex=0;
    }
    function setCheck(check, value) { check.textContent=value; check.setAttribute('aria-checked',String(value==='☑')); }
    function toggleCheck(check) {
        const before=check.textContent, after=before==='☑'?'☐':'☑';
        setCheck(check,after); checkUndo.push({check,before,after}); checkRedo=[]; changed();
    }
    function exec(name, value = null) { document.execCommand(name,false,value); }
    function insertHTML(value) { exec('insertHTML',value); }
    function escapeHTML(value) { const node = document.createElement('span'); node.textContent = value; return node.innerHTML; }
    function cellAtCaret() { return element(getSelection().anchorNode)?.closest('td,th'); }
    function selectCell(cell) { if (cell) { select(cell); cell.scrollIntoView({block:'nearest'}); } }
    function replaceNode(node, replacement) {
        const range=document.createRange(); range.selectNode(node);
        getSelection().removeAllRanges(); getSelection().addRange(range);
        insertHTML(replacement.outerHTML);
    }
    function editTable(name) {
        const cell=cellAtCaret(); if (!cell) return;
        const original=cell.closest('table'), copy=original.cloneNode(true);
        let row=cell.parentElement.rowIndex, column=cell.cellIndex;
        if (name==='tableRow') {
            const section=copy.rows[row].parentElement;
            const index=row===0?0:copy.rows[row].sectionRowIndex+1;
            const body=section.tagName==='THEAD'?(copy.tBodies[0]||copy.createTBody()):section;
            const newRow=body.insertRow(index);
            for (let i=0;i<cell.parentElement.cells.length;i++) newRow.insertCell().innerHTML='<br>';
            row=newRow.rowIndex; column=0;
        } else if (name==='tableColumn') {
            for (const tr of copy.rows) { const newCell=document.createElement(tr.rowIndex===0?'th':'td'); newCell.innerHTML='<br>'; tr.insertBefore(newCell,tr.cells[column+1]||null); }
            column++;
        } else if (name==='deleteTableRow') {
            if (row===0 || copy.rows.length<=2) return;
            copy.deleteRow(row); row=Math.min(row,copy.rows.length-1);
        } else if (name==='deleteTableColumn') {
            if (copy.rows[0].cells.length<=1) return;
            for (const tr of copy.rows) if (tr.cells[column]) tr.deleteCell(column);
            column=Math.min(column,copy.rows[0].cells.length-1);
        }
        const before=new Set(editor.querySelectorAll('table'));
        replaceNode(original,copy);
        const added=Array.from(editor.querySelectorAll('table')).find(item=>!before.has(item));
        selectCell(added?.rows[row]?.cells[column]);
    }
    function command(name, value) {
        if (editor.contentEditable !== 'true') return;
        focusEditor();
        switch (name) {
            case 'undo': case 'redo': {
                const history=name==='undo'?checkUndo:checkRedo, other=name==='undo'?checkRedo:checkUndo, step=history.pop();
                if (step && inside(step.check)) { setCheck(step.check,name==='undo'?step.before:step.after); other.push(step); }
                else exec(name);
                break;
            }
            case 'bold': case 'italic': case 'strikeThrough': case 'insertUnorderedList': case 'insertOrderedList': exec(name); break;
            case 'heading': exec('formatBlock',value); break;
            case 'check': {
                exec('insertUnorderedList');
                const li = element(getSelection().anchorNode)?.closest('li');
                if (li && !li.querySelector('.check')) {
                    const check = document.createElement('span'); check.className='check'; check.textContent='☐'; prepareCheck(check);
                    const container = li.firstElementChild?.tagName === 'P' ? li.firstElementChild : li;
                    container.prepend(check,document.createTextNode(' '));
                }
                break;
            }
            case 'code': insertHTML('<code>'+escapeHTML(getSelection().toString() || value)+'</code>'); break;
            case 'link': {
                const label = getSelection().toString() || value;
                const link=document.createElement('a'); link.dataset.link=value; link.textContent=label;
                insertHTML(link.outerHTML); break;
            }
            case 'hr': exec('insertHorizontalRule'); break;
            case 'table': {
                const before = new Set(editor.querySelectorAll('table'));
                insertHTML(value+'<p><br></p>');
                const added = Array.from(editor.querySelectorAll('table')).find(table=>!before.has(table));
                if (added) selectCell(added.rows[0].cells[0]);
                break;
            }
            case 'image': {
                const inCell=!!cellAtCaret(); insertHTML(value);
                exec(inCell?'insertLineBreak':'insertParagraph'); break;
            }
            case 'prepend': select(editor); insertHTML(value+'<p><br></p>'); break;
            case 'pasteText': if (value) exec('insertText',value); break;
            case 'tableRow': case 'tableColumn': case 'deleteTableRow': case 'deleteTableColumn': editTable(name); break;
        }
        changed();
    }
    editor.addEventListener('keydown', event => {
        if ((event.key===' ' || event.key==='Enter') && event.target.classList.contains('check')) { event.preventDefault(); toggleCheck(event.target); return; }
        if (event.key === 'Tab') {
            const cell = cellAtCaret();
            if (cell) {
                const cells = Array.from(cell.closest('table').querySelectorAll('td,th'));
                const next = cells[cells.indexOf(cell)+(event.shiftKey?-1:1)];
                if (next) { event.preventDefault(); selectCell(next); }
                else if (!event.shiftKey) { event.preventDefault(); command('tableRow',''); }
            } else if (element(getSelection().anchorNode)?.closest('li')) { event.preventDefault(); exec(event.shiftKey?'outdent':'indent'); changed(); }
        }
        if (event.key === 'Enter' && cellAtCaret()) { event.preventDefault(); exec('insertLineBreak'); changed(); }
    });
    editor.addEventListener('click', event => {
        const check = event.target.closest('.check');
        if (check) {
            event.preventDefault(); toggleCheck(check);
        }
        else if (event.target.closest('a')) event.preventDefault();
    });
    function pasteImage(file) {
        const version=token;
        const reader = new FileReader(); reader.onload = () => window.webkit.messageHandlers.note.postMessage({token:version,image:String(reader.result).split(',')[1]}); reader.readAsDataURL(file);
    }
    editor.addEventListener('paste', event => {
        event.preventDefault(); const data=event.clipboardData;
        const image=Array.from(data.files).find(file=>file.type.startsWith('image/'));
        if (image) { remember(); pasteImage(image); }
        else exec('insertText',data.getData('text/plain'));
    });
    editor.addEventListener('drop', event => {
        event.preventDefault();
        const range=document.caretRangeFromPoint(event.clientX,event.clientY);
        if (range && inside(range.startContainer)) { getSelection().removeAllRanges();getSelection().addRange(range);remember(); }
        const image=Array.from(event.dataTransfer.files).find(file=>file.type.startsWith('image/'));
        if (image) pasteImage(image); else exec('insertText',event.dataTransfer.getData('text/plain'));
    });
    """#
}
