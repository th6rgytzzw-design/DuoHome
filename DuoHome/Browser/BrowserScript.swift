import WebKit

/// The JavaScript the Browser injects into every page. It runs in its own content world, so
/// pages can't see or break it, but it shares the page's DOM.
///
/// Every function takes the cursor position in the web view's points plus the web view's size,
/// and converts that to the page's CSS coordinates through `visualViewport`, so it stays right
/// when the page is zoomed or laid out at desktop width.
enum BrowserScript {
    static let world = WKContentWorld.world(name: "DuoHomeBrowser")

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world)
    }

    static let source = #"""
(function () {
  if (window.__duo) return;

  var lastHover = null;
  var activeField = null;
  var activeSelect = null;

  function win(el) {
    return (el && el.ownerDocument && el.ownerDocument.defaultView) || window;
  }

  function toClient(x, y, w, h) {
    var vv = window.visualViewport;
    if (!vv || !w || !h) return [x, y];
    return [vv.offsetLeft + x * vv.width / w, vv.offsetTop + y * vv.height / h];
  }

  function scaleOf(w) {
    var vv = window.visualViewport;
    return (vv && w) ? vv.width / w : 1;
  }

  // The element under a point, looking inside same-origin frames and open shadow roots.
  function deepAt(cx, cy) {
    var el = document.elementFromPoint(cx, cy), x = cx, y = cy, guard = 0;
    while (el && guard++ < 10) {
      if (el.tagName === 'IFRAME' || el.tagName === 'FRAME') {
        var inner = null;
        try { inner = el.contentDocument; } catch (e) { inner = null; }
        if (!inner) break;
        var r = el.getBoundingClientRect();
        x -= r.left + el.clientLeft;
        y -= r.top + el.clientTop;
        var next = inner.elementFromPoint(x, y);
        if (!next) break;
        el = next;
        continue;
      }
      if (el.shadowRoot && el.shadowRoot.elementFromPoint) {
        var s = el.shadowRoot.elementFromPoint(x, y);
        if (s && s !== el) { el = s; continue; }
      }
      break;
    }
    return { el: el, x: x, y: y };
  }

  function parentOf(el) {
    return el.parentElement || (el.parentNode && el.parentNode.host) || null;
  }

  var TEXT_TYPES = { '': 1, text: 1, search: 1, email: 1, url: 1, tel: 1, password: 1, number: 1 };

  function textField(el) {
    if (!el || el.nodeType !== 1) return null;
    if (el.isContentEditable) {
      var root = el;
      while (root.parentElement && root.parentElement.isContentEditable) root = root.parentElement;
      return root;
    }
    if (el.tagName === 'TEXTAREA') return (el.disabled || el.readOnly) ? null : el;
    if (el.tagName === 'INPUT') {
      if (el.disabled || el.readOnly) return null;
      var t = (el.getAttribute('type') || '').toLowerCase();
      return TEXT_TYPES[t] ? el : null;
    }
    return null;
  }

  var CLICKABLE = 'a[href],button,input,select,textarea,label,summary,[role=button],[role=link],' +
    '[role=menuitem],[role=tab],[role=checkbox],[role=radio],[role=option],[role=switch],[onclick]';

  function kindOf(el) {
    if (!el || el.nodeType !== 1) return 'none';
    if (textField(el)) return 'text';
    var c = el.closest ? el.closest(CLICKABLE) : null;
    if (c && !c.disabled) return 'pointer';
    try {
      if (win(el).getComputedStyle(el).cursor === 'pointer') return 'pointer';
    } catch (e) {}
    return 'none';
  }

  function scrollable(e, dx, dy) {
    var s;
    try { s = win(e).getComputedStyle(e); } catch (err) { return false; }
    var y = dy !== 0 && /(auto|scroll|overlay)/.test(s.overflowY) && e.scrollHeight > e.clientHeight + 1;
    var x = dx !== 0 && /(auto|scroll|overlay)/.test(s.overflowX) && e.scrollWidth > e.clientWidth + 1;
    return x || y;
  }

  // Is there a scrolling box (not the page itself) under this element?
  function innerScroller(el) {
    var e = el, depth = 0;
    while (e && e.nodeType === 1 && depth++ < 40) {
      if (e === document.body || e === document.documentElement) return false;
      if (scrollable(e, 1, 1)) return true;
      e = parentOf(e);
    }
    return false;
  }

  function fire(el, type, x, y, extra) {
    var w = win(el);
    var init = {
      bubbles: true, cancelable: true, composed: true, view: w,
      clientX: x, clientY: y, screenX: x, screenY: y, button: 0, buttons: 0
    };
    if (extra) for (var k in extra) init[k] = extra[k];
    var ev;
    if (type.indexOf('pointer') === 0 && w.PointerEvent) {
      init.pointerId = 1;
      init.pointerType = 'mouse';
      init.isPrimary = true;
      ev = new w.PointerEvent(type, init);
    } else {
      ev = new w.MouseEvent(type, init);
    }
    ev.__duo = true;
    return el.dispatchEvent(ev);
  }

  function ancestors(el) {
    var list = [];
    while (el && list.length < 60) { list.push(el); el = parentOf(el); }
    return list;
  }

  // Links that open a new window become a new tab in DuoHome instead (pages can't open
  // windows from a synthetic click).
  window.addEventListener('click', function (e) {
    if (!e.__duo || e.defaultPrevented) return;
    var path = e.composedPath ? e.composedPath() : [e.target];
    for (var i = 0; i < path.length; i++) {
      var n = path[i];
      if (n && n.tagName === 'A' && n.href) {
        var target = (n.getAttribute('target') || '').toLowerCase();
        if (target && target !== '_self' && target !== '_top' && target !== '_parent') {
          e.preventDefault();
          e.__duoNewTab = n.href;
        }
        return;
      }
    }
  }, false);

  function labelFor(f) {
    var t = f.getAttribute('aria-label') || f.getAttribute('placeholder') || '';
    if (!t && f.id) {
      try {
        var l = f.ownerDocument.querySelector('label[for="' + CSS.escape(f.id) + '"]');
        if (l) t = l.innerText;
      } catch (e) {}
    }
    if (!t && f.closest) {
      var p = f.closest('label');
      if (p) t = p.innerText;
    }
    if (!t) t = f.getAttribute('title') || f.getAttribute('name') || '';
    return (t || '').trim().slice(0, 80);
  }

  function hover(px, py, w, h) {
    var c = toClient(px, py, w, h);
    var hit = deepAt(c[0], c[1]);
    var el = hit.el, x = hit.x, y = hit.y;
    if (el !== lastHover) {
      var oldChain = (lastHover && lastHover.isConnected) ? ancestors(lastHover) : [];
      var newChain = el ? ancestors(el) : [];
      if (oldChain.length) {
        fire(lastHover, 'pointerout', x, y);
        fire(lastHover, 'mouseout', x, y);
        oldChain.forEach(function (n) {
          if (newChain.indexOf(n) < 0) {
            fire(n, 'pointerleave', x, y, { bubbles: false });
            fire(n, 'mouseleave', x, y, { bubbles: false });
          }
        });
      }
      if (el) {
        fire(el, 'pointerover', x, y);
        fire(el, 'mouseover', x, y);
        newChain.slice().reverse().forEach(function (n) {
          if (oldChain.indexOf(n) < 0) {
            fire(n, 'pointerenter', x, y, { bubbles: false });
            fire(n, 'mouseenter', x, y, { bubbles: false });
          }
        });
      }
      lastHover = el;
    }
    if (el) {
      fire(el, 'pointermove', x, y);
      fire(el, 'mousemove', x, y);
    }
    return kindOf(el) + (el && innerScroller(el) ? ':inner' : '');
  }

  function click(px, py, w, h) {
    var c = toClient(px, py, w, h);
    var hit = deepAt(c[0], c[1]);
    var el = hit.el, x = hit.x, y = hit.y;
    if (!el) return JSON.stringify({ kind: 'none' });
    var field = textField(el);

    fire(el, 'pointerdown', x, y, { buttons: 1 });
    var downOK = fire(el, 'mousedown', x, y, { buttons: 1 });
    if (field) {
      try { field.focus({ preventScroll: true }); } catch (e) { field.focus(); }
    } else if (downOK && el.closest) {
      var focusable = el.closest('a[href],button,input,select,textarea,summary,[tabindex]');
      if (focusable && focusable.focus) {
        try { focusable.focus({ preventScroll: true }); } catch (e) {}
      }
    }
    fire(el, 'pointerup', x, y);
    fire(el, 'mouseup', x, y);

    var sel = el.closest ? el.closest('select') : null;
    if (sel && !sel.disabled) {
      activeSelect = sel;
      var opts = [];
      for (var i = 0; i < sel.options.length; i++) {
        var o = sel.options[i];
        opts.push({ text: (o.label || o.text || '').trim(), disabled: !!o.disabled });
      }
      return JSON.stringify({ kind: 'select', options: opts, selected: sel.selectedIndex, label: labelFor(sel) });
    }

    var w2 = win(el);
    var ev = new w2.MouseEvent('click', {
      bubbles: true, cancelable: true, composed: true, view: w2, detail: 1,
      clientX: x, clientY: y, screenX: x, screenY: y, button: 0, buttons: 0
    });
    ev.__duo = true;
    el.dispatchEvent(ev);

    if (field) {
      activeField = field;
      var type = (field.getAttribute('type') || 'text').toLowerCase();
      return JSON.stringify({
        kind: 'text',
        value: field.isContentEditable ? field.innerText : field.value,
        secure: type === 'password',
        multiline: field.tagName === 'TEXTAREA' || field.isContentEditable,
        inputType: field.isContentEditable ? 'text' : type,
        label: labelFor(field)
      });
    }
    if (ev.__duoNewTab) return JSON.stringify({ kind: 'newTab', url: ev.__duoNewTab });
    return JSON.stringify({ kind: 'clicked' });
  }

  function context(px, py, w, h) {
    var c = toClient(px, py, w, h);
    var hit = deepAt(c[0], c[1]);
    var el = hit.el, x = hit.x, y = hit.y;
    if (!el) return JSON.stringify({ handled: false });
    fire(el, 'pointerdown', x, y, { button: 2, buttons: 2 });
    fire(el, 'mousedown', x, y, { button: 2, buttons: 2 });
    fire(el, 'pointerup', x, y, { button: 2 });
    fire(el, 'mouseup', x, y, { button: 2 });
    var notPrevented = fire(el, 'contextmenu', x, y, { button: 2 });
    var a = el.closest ? el.closest('a[href]') : null;
    var img = el.closest ? el.closest('img') : null;
    return JSON.stringify({
      handled: !notPrevented,
      link: a ? a.href : null,
      linkText: a ? (a.innerText || '').trim().slice(0, 80) : null,
      image: img ? (img.currentSrc || img.src || null) : null
    });
  }

  function key(f, type) {
    var w = win(f);
    var ev = new w.KeyboardEvent(type, { key: 'Enter', code: 'Enter', bubbles: true, cancelable: true, composed: true, view: w });
    try {
      Object.defineProperty(ev, 'keyCode', { get: function () { return 13; } });
      Object.defineProperty(ev, 'which', { get: function () { return 13; } });
    } catch (e) {}
    return f.dispatchEvent(ev);
  }

  function setText(value, enter) {
    var f = activeField;
    if (!f || !f.isConnected) return false;
    var w = win(f);
    try { f.focus({ preventScroll: true }); } catch (e) { f.focus(); }
    if (f.isContentEditable) {
      var doc = f.ownerDocument, sel = doc.getSelection(), range = doc.createRange();
      range.selectNodeContents(f);
      sel.removeAllRanges();
      sel.addRange(range);
      var ok = false;
      try { ok = doc.execCommand('insertText', false, value); } catch (e) { ok = false; }
      if (!ok) {
        f.innerText = value;
        f.dispatchEvent(new w.InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: value }));
      }
    } else {
      // The native setter, so frameworks like React notice the change.
      var proto = f.tagName === 'TEXTAREA' ? w.HTMLTextAreaElement.prototype : w.HTMLInputElement.prototype;
      var desc = Object.getOwnPropertyDescriptor(proto, 'value');
      if (desc && desc.set) desc.set.call(f, value); else f.value = value;
      f.dispatchEvent(new w.InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: value }));
      f.dispatchEvent(new w.Event('change', { bubbles: true }));
    }
    if (enter) {
      var notPrevented = key(f, 'keydown');
      key(f, 'keypress');
      key(f, 'keyup');
      if (notPrevented && f.form && f.tagName === 'INPUT') {
        try {
          if (f.form.requestSubmit) f.form.requestSubmit(); else f.form.submit();
        } catch (e) {}
      }
    }
    return true;
  }

  function choose(index) {
    var s = activeSelect;
    if (!s || !s.isConnected) return false;
    var w = win(s);
    var desc = Object.getOwnPropertyDescriptor(w.HTMLSelectElement.prototype, 'selectedIndex');
    if (desc && desc.set) desc.set.call(s, index); else s.selectedIndex = index;
    s.dispatchEvent(new w.Event('input', { bubbles: true }));
    s.dispatchEvent(new w.Event('change', { bubbles: true }));
    return true;
  }

  // Scrolls the box under the cursor (for pages whose content scrolls inside a box rather than
  // the page itself), handing off to the next box out when one reaches its end.
  function scrollAt(px, py, w, h, dx, dy, smooth) {
    var k = scaleOf(w);
    dx *= k;
    dy *= k;
    var c = toClient(px, py, w, h);
    var e = deepAt(c[0], c[1]).el;
    var behavior = smooth ? 'smooth' : 'auto';
    var depth = 0;
    while (e && e.nodeType === 1 && depth++ < 60) {
      if (e !== document.body && e !== document.documentElement && scrollable(e, dx, dy)) {
        var top = e.scrollTop, left = e.scrollLeft;
        e.scrollBy({ left: dx, top: dy, behavior: behavior });
        if (smooth || e.scrollTop !== top || e.scrollLeft !== left) return true;
      }
      e = parentOf(e);
    }
    window.scrollBy({ left: dx, top: dy, behavior: behavior });
    return false;
  }

  window.__duo = {
    hover: hover,
    click: click,
    context: context,
    setText: setText,
    choose: choose,
    scrollAt: scrollAt
  };
})();
"""#
}
