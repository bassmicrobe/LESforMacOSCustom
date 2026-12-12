// SPDX-License-Identifier: MIT
// Execute the actual embedded handlers without a browser or live API requests.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const readSource = (name) => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');

function menuEditor() {
  const source = readSource('menus/menuconfiggui.lua');
  const handlers = source.slice(source.indexOf('function mvp('), source.indexOf('window.addEventListener(\'beforeunload'));
  const category = { plugins: [{ name: 'Lead' }, { name: 'Bass' }] };
  const focus = [];
  const context = vm.createContext({
    state: { categories: [category], nocategory: [{ name: '音色', query: '音色 vst' }] },
    sel: 0, dsrc: -1, markDirty() {}, rr() {}, render() {}, rl() {},
    focusPlugin: (i) => focus.push(i), focusCategory: () => focus.push('category'),
    document: {
      addEventListener() {}, querySelectorAll() { return []; },
      getElementById() { return { classList: { remove() {} }, setAttribute() {} }; },
    },
    lastPickerFocus: null,
  });
  vm.runInContext(handlers, context);
  return { context, category, focus };
}

test('menu editor: plugin names matching object properties remain searchable', () => {
  const { context } = menuEditor();
  const list = {};
  context.document.getElementById = () => list;
  context.i18n = { pickerEmpty: 'no results' };
  context.escH = String;
  context.vst3All = ['constructor', 'toString', 'Lead'].map(name => ({ name }));
  context.renderPicker('con');
  assert.match(list.innerHTML, /data-name="constructor"/);
  context.renderPicker('');
  assert.match(list.innerHTML, /data-name="toString"/);
  assert.doesNotMatch(list.innerHTML, /data-name="Lead"/);
});

test('menu editor: moving a row keeps focus near the edit, including the last row', () => {
  const { context, focus } = menuEditor();
  context.rmp(1);
  context.mvp(0, { value: 'n' });
  assert.deepEqual(focus, [0, 'category']);
});

test('menu editor: a drop without an internal drag does not reorder entries', () => {
  const { context, category } = menuEditor();
  context.dsd({ preventDefault() {}, currentTarget: { classList: { remove() {} } } }, 0);
  assert.deepEqual(category.plugins.map(p => p.name), ['Lead', 'Bass']);
});

test('menu editor: reassigning an uncategorized plugin keeps its custom query', () => {
  const { context, category } = menuEditor();
  context.addFromPicker('音色');
  assert.equal(category.plugins.at(-1).query, '音色 vst');
  assert.equal(context.state.nocategory.length, 0);
});

function layoutEditor(width = 440) {
  const body = { clientWidth: width, getBoundingClientRect: () => ({ left: 0 }) };
  const left = { style: {} };
  const right = {};
  const divider = {
    events: {}, attrs: {}, offsetWidth: 12,
    setAttribute(k, v) { this.attrs[k] = String(v); },
    addEventListener(k, fn) { this.events[k] = fn; },
    setPointerCapture(id) { this.capture = id; },
    hasPointerCapture(id) { return this.capture === id; },
    focus() {},
  };
  const state = { categories: [
    { name: 'A' }, { name: 'FX', depth: 2 }, { name: 'Gate', depth: 3 },
    { name: 'EQ', depth: 2 }, { name: 'B' }, { name: 'FX', depth: 2 }
  ] };
  const context = vm.createContext({
    sel: 2, state, focusCategory(i) { context.focused = i; },
    render() {}, markDirty() { context.dirty = true; },
    document: { getElementById: id => ({ mcBody: body, mcLeft: left, mcRight:right, mcDivider: divider })[id] },
    window: { addEventListener(k, fn) { context[k] = fn; } },
  });
  const script = readSource('util/menuconfiglayout.lua').match(/M\.script = \[\[([\s\S]+?)\n\]\]/)[1];
  vm.runInContext(script, context);
  return { context, body, left, right, divider };
}

test('menu editor: keyboard and pointer resizing preserve space for the other column', () => {
  const { context, body, left, divider } = layoutEditor();
  const width = () => parseInt(left.style.width, 10);
  const press = key => divider.events.keydown({ key, preventDefault() {} });
  const initial = width();
  press('ArrowRight');
  assert.ok(width() > initial);
  press('ArrowLeft');
  assert.equal(width(), initial);
  press('End');
  assert.equal(width(), +divider.attrs['aria-valuemax']);
  assert.ok(440 - width() - divider.offsetWidth >= 180);
  press('Home');
  assert.equal(width(), +divider.attrs['aria-valuemin']);
  divider.events.pointerdown({ button: 0, pointerId: 3, preventDefault() {} });
  divider.events.pointermove({ pointerId: 3, clientX: 200 });
  assert.equal(+divider.attrs['aria-valuenow'], width());
  assert.ok(width() > 180 && width() <= 200);
  body.clientWidth = 320;
  context.resize();
  assert.ok(320 - width() - divider.offsetWidth >= 160);
  assert.equal(context.dirty, undefined);
});

test('menu editor: sibling movement carries the subtree and never crosses a parent boundary', () => {
  const { context } = layoutEditor();
  const names = () => Array.from(context.state.categories, c => c.name);
  context.moveFolder(1, -1);
  assert.equal(context.dirty, undefined);
  context.moveFolder(1, 1);
  assert.deepEqual(names(), ['A', 'EQ', 'FX', 'Gate', 'B', 'FX']);
  assert.equal(context.sel, 3);
  assert.equal(context.focused, 2);
  context.moveFolder(0, 1);
  assert.deepEqual(names(), ['B', 'FX', 'A', 'EQ', 'FX', 'Gate']);
  assert.equal(context.sel, 5);
  assert.equal(context.focused, 2);
});

test('menu editor: a narrow right column uses compact controls even in a wide window', () => {
  const { divider, right } = layoutEditor(860);
  const press = key => divider.events.keydown({key, preventDefault() {}});
  press('End');
  assert.equal(right.className, 'compact');
  press('Enter');
  assert.equal(right.className, '');
});

test('menu editor: flattening requires an explicit confirmation before sending a save', () => {
  const { context } = menuEditor();
  const sent = [];
  const layout = { value: 'flatten' };
  const target = { className: '' };
  Object.assign(context, {
    dirty: true, saving: false, editRevision: 2, setSaveEnabled() {}, setTimeout() {},
    document: { getElementById: id => id === 'mcLayout' ? layout : target },
    window: { webkit: { messageHandlers: { lesMenuConfig: {
      postMessage(value) { sent.push(JSON.parse(value)); }
    } } } },
    confirm: () => false, i18n: { saving: 'saving', flattenConfirm: 'flatten?' },
  });
  context.saveData();
  assert.equal(context.saving, false);
  assert.equal(sent.length, 0);
  context.confirm = () => true;
  context.saveData();
  assert.equal(sent[0].layout, 'flatten');
});

function keyboardHandler(name, inputId) {
  const source = readSource(name);
  const tag = source.match(new RegExp(`<(?:textarea|input) id="${inputId}"[\\s\\S]*?>`));
  assert.ok(tag, `${name}: ${inputId} input exists`);
  const inline = tag[0].match(/onkeydown="([^"]+)"/)[1];
  const onKey = inline === 'onKey(event)'
    ? source.match(/function onKey\(e\) \{[\s\S]*?\n\}/)[0]
    : '';
  const counts = { submit: 0, prevented: 0, blurred: 0 };
  const context = vm.createContext({
    send: () => { counts.submit += 1; },
    submit: () => { counts.submit += 1; },
    ask: () => { counts.submit += 1; },
    addNote: () => { counts.submit += 1; },
    switchTrack: () => { counts.submit += 1; },
  });
  vm.runInContext(`${onKey}\nfunction handle(event) { ${inline} }`, context);
  return {
    counts,
    press: (options = {}) => context.handle.call({
      value: '変換中の日本語',
      blur: () => { counts.blurred += 1; },
    }, {
      key: 'Enter',
      metaKey: true,
      keyCode: 13,
      isComposing: false,
      preventDefault: () => { counts.prevented += 1; },
      ...options,
    }),
  };
}

const cases = [
  ['AI chat', 'ai/chat.lua', 'inp'],
  ['AI recommendations', 'ai/recommend.lua', 'inp'],
  ['project notes', 'tracking/projectnotes.lua', 'inp'],
  ['track notes', 'tracking/tracknotes.lua', 'inp'],
  ['track name', 'tracking/tracknotes.lua', 'trackInput'],
];

test('AI chat restores the failed draft and enables retry', () => {
  const declaration = readSource('ai/chat.lua').match(/function onReply\([^)]*\) \{[\s\S]*?\n\}/)[0];
  const input = { value: '', disabled: true, focus() { this.focused = true; } };
  const button = { disabled: true };
  const context = vm.createContext({
    sending: true,
    document: { getElementById: (id) => id === 'inp' ? input : button },
    resizeTA: () => {},
  });
  vm.runInContext(declaration, context);
  context.onReply(false, '書き直したくない質問');
  assert.equal(input.value, '書き直したくない質問');
  assert.equal(input.disabled, false);
  assert.equal(button.disabled, false);
  assert.equal(input.focused, true);
  assert.equal(context.sending, false);
});

for (const [label, path, inputId] of cases) {
  test(`${label}: IME confirmation does not submit or switch context`, () => {
    for (const composition of [{ isComposing: true }, { keyCode: 229 }]) {
      const handler = keyboardHandler(path, inputId);
      handler.press(composition);
      assert.deepEqual(handler.counts, { submit: 0, prevented: 0, blurred: 0 });
    }
  });

  test(`${label}: the normal shortcut still submits once`, () => {
    const handler = keyboardHandler(path, inputId);
    handler.press();
    assert.equal(handler.counts.submit, 1);
  });

  if (inputId === 'inp') {
    test(`${label}: plain Enter remains available for a newline`, () => {
      const handler = keyboardHandler(path, inputId);
      handler.press({ metaKey: false });
      assert.deepEqual(handler.counts, { submit: 0, prevented: 0, blurred: 0 });
    });
  }
}

for (const [label, path] of [['project notes', 'tracking/projectnotes.lua'], ['track notes', 'tracking/tracknotes.lua']]) {
  function contextGuard({ draft = '', pending = false, accepted = false } = {}) {
    const source = readSource(path);
    const declaration = source.match(/function confirmContextChange\(\) \{[\s\S]*?\n\}/);
    assert.ok(declaration, `${label} has a context-change guard`);
    let prompts = 0;
    const context = vm.createContext({
      notePending: pending,
      deletionPending: false,
      document: { getElementById: (id) => id === 'inp' ? { value: draft } : { disabled: false } },
      setStatus: () => {},
      confirm: () => { prompts += 1; return accepted; },
    });
    vm.runInContext(declaration[0], context);
    return { result: context.confirmContextChange(), prompts };
  }

  test(`${label}: pending saves block context changes without discarding input`, () => {
    assert.deepEqual(contextGuard({ draft: '未保存のメモ', pending: true, accepted: true }), { result: false, prompts: 0 });
  });

  test(`${label}: draft disposal requires confirmation`, () => {
    assert.deepEqual(contextGuard({ draft: '未保存のメモ', accepted: false }), { result: false, prompts: 1 });
    assert.deepEqual(contextGuard({ draft: '未保存のメモ', accepted: true }), { result: true, prompts: 1 });
  });

  test(`${label}: an empty draft changes context without a prompt`, () => {
    assert.deepEqual(contextGuard(), { result: true, prompts: 0 });
  });
}
