// =============================================================================
//  Theme picker window (macOS), used by "Apply UpNote Theme.command"
//
//  Opens when "Apply UpNote Theme.command" is started without --css. Lists
//  every .css file in the themes folder and its subfolders, shows the
//  screenshot saved next to the selected one (same name, .png or .jpg) and the
//  theme that is currently applied.
//
//  This file only draws the window - it doesn't touch UpNote itself. Apply,
//  Reapply and Remove run "Apply UpNote Theme.command" again with --css THEME
//  or --remove, exactly as you could from Terminal, and show its progress in
//  the status bar. Its full output also appears in the Terminal window.
//
//  Built with AppKit (the macOS window toolkit) through JavaScript for
//  Automation, which comes with macOS. Nothing is downloaded.
//
//  Arguments: ENGINE THEMES_DIR SETTINGS_FILE UPNOTE_APP RESTART(1/0)
// =============================================================================

ObjC.import('Cocoa');

let ENGINE, THEMES_DIR, SETTINGS_FILE, APP, RESTART;
const fm = $.NSFileManager.defaultManager;

// AppKit constants used below
const WINDOW_STYLE = 1 | 2 | 4 | 8;   // titled, closable, miniaturizable, resizable
const BACKING_BUFFERED = 2;
const RESIZE = { minX: 1, width: 2, maxX: 4, minY: 8, height: 16, maxY: 32 };   // NSAutoresizingMaskOptions
const IMAGE_SCALE_TO_FIT = 3;          // NSImageScaleProportionallyUpOrDown
const ALERT_CRITICAL = 2;
const ANY_EVENT = Number.MAX_SAFE_INTEGER;
const NIL = $();                       // an empty Objective-C value (JavaScript's null would arrive as NSNull)

// ---------------------------------------------------------------------------
// Themes and settings (read only - "Apply UpNote Theme.command" writes them)
// ---------------------------------------------------------------------------

function readText(path) {
  const s = $.NSString.stringWithContentsOfFileEncodingError($(path), $.NSUTF8StringEncoding, null);
  return s.isNil() ? '' : ObjC.unwrap(s);
}

const exists = (path) => fm.fileExistsAtPath($(path));

// Line 1 of upnote-settings.txt: the applied theme, or '' for none.
function currentTheme() {
  return readText(SETTINGS_FILE).split('\n')[0].trim();
}

// A theme name is its path inside the themes folder (e.g. Dark/nord.css), or
// a full path for a theme that is somewhere else.
function themePath(name) {
  return name.startsWith('/') ? name : THEMES_DIR + '/' + name;
}

// Names of all themes, sorted.
function listThemes() {
  const found = [];
  const walk = fm.enumeratorAtPath($(THEMES_DIR));
  if (walk.isNil()) return found;
  for (let p = walk.nextObject; !p.isNil(); p = walk.nextObject) {
    const name = ObjC.unwrap(p);
    const file = name.split('/').pop();
    if (/\.css$/i.test(file) && !file.startsWith('.')) found.push(name);
  }
  return found.sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()));
}

// The image next to a theme, with the same name, or ''.
function screenshotFor(cssPath) {
  const base = cssPath.replace(/\.css$/i, '');
  for (const ext of ['.png', '.jpg', '.jpeg']) {
    if (exists(base + ext)) return base + ext;
  }
  return '';
}

// Which UpNote appearance a theme restyles: 'Light Mode' if its rules only
// use .light-theme, 'Dark Mode' if only .dark-theme, 'Mixed' for both or none.
function themeMode(cssPath) {
  const css = readText(cssPath).replace(/\/\*[\s\S]*?\*\//g, '');   // ignore comments
  const light = /\.light-theme\b/.test(css), dark = /\.dark-theme\b/.test(css);
  return light === dark ? 'Mixed' : light ? 'Light Mode' : 'Dark Mode';
}

// ---------------------------------------------------------------------------
// Window state
// ---------------------------------------------------------------------------

let themes = [];
let busy = false;
let job = null;   // the running "Apply UpNote Theme.command": { task, name, output }
let ui = {};      // the window and its controls

// Button clicks, menu commands and new output from "Apply UpNote Theme.command"
// are all added to this list by AppKit itself (each one calls the list's
// addObject: method), and the loop at the end of this file handles them.
// That way no JavaScript has to be called from inside AppKit.
const inbox = $.NSMutableArray.array;

function selectedName() {
  const row = Number(ui.table.selectedRow);
  return row >= 0 && row < themes.length ? themes[row] : '';
}

function showCurrent() {
  const current = currentTheme();
  ui.current.stringValue = $('Current theme:\n' + (current || "(none - UpNote's original look)"));
  ui.current.toolTip = $(current);
  ui.table.enabled = !busy;
  ui.apply.enabled = !busy && selectedName() !== '';
  ui.reapply.enabled = !busy && current !== '';
  ui.remove.enabled = !busy && current !== '';
  ui.window.standardWindowButton(0).enabled = !busy;   // no closing while UpNote is being patched
}

function showScreenshot() {
  const name = selectedName();
  let image = NIL, note = '';
  if (name) {
    const file = screenshotFor(themePath(name));
    if (!file) {
      note = 'No screenshot for this theme';
    } else {
      image = $.NSImage.alloc.initWithContentsOfFile($(file));
      if (image.isNil()) { note = "Can't show the screenshot: " + file; }
    }
  }
  ui.picture.image = image;
  ui.noPicture.stringValue = $(note);
  ui.mode.stringValue = $(name ? 'Theme based on: ' + themeMode(themePath(name)) : '');
}

function setStatus(text) {
  ui.status.stringValue = $(text);
}

// Keep Remove/Reapply lined up with the screenshot's left edge, also when
// the divider between the list and the screenshot is dragged.
function layoutBar() {
  const x = listWidth() + Number(ui.split.dividerThickness) + 16;
  const y = ui.remove.frame.origin.y;
  const cur = ui.current.frame;
  ui.current.setFrame($.NSMakeRect(14, cur.origin.y, Math.max(x - 30, 60), cur.size.height));
  ui.remove.setFrameOrigin($.NSMakePoint(x, y));
  ui.reapply.setFrameOrigin($.NSMakePoint(x + ui.remove.frame.size.width + 10, y));
  // The mode label fills the space between Reapply and Apply, text on the right.
  const modeX = Number(ui.reapply.frame.origin.x) + Number(ui.reapply.frame.size.width) + 10;
  const modeW = Number(ui.apply.frame.origin.x) - 10 - modeX;
  ui.mode.setFrame($.NSMakeRect(modeX, ui.mode.frame.origin.y, Math.max(modeW, 0), ui.mode.frame.size.height));
}

const listWidth = () => Number(ui.split.subviews.objectAtIndex(0).frame.size.width);

// ---------------------------------------------------------------------------
// Applying: run "Apply UpNote Theme.command" and follow its output
// ---------------------------------------------------------------------------

// name: the theme to apply, or '' to restore UpNote's original look.
function startJob(name) {
  if (busy) return;
  const args = [ENGINE];
  if (name) {
    const css = themePath(name);
    if (!exists(css)) { fail(name, 'Theme file not found: ' + css); return; }
    args.push('--css', css);
  } else {
    args.push('--remove');
  }
  if (!RESTART) args.push('--no-restart');
  args.push(APP);

  const task = $.NSTask.alloc.init;
  task.launchPath = $('/bin/zsh');
  task.arguments = $(args);
  const pipe = $.NSPipe.pipe;
  task.standardOutput = pipe;
  task.standardError = pipe;
  task.standardInput = $.NSFileHandle.fileHandleWithNullDevice;

  // Each piece of output arrives as a notification in the inbox, so the
  // window keeps responding while UpNote is being patched.
  const reader = pipe.fileHandleForReading;
  $.NSNotificationCenter.defaultCenter.addObserverSelectorNameObject(
    inbox, 'addObject:', $.NSFileHandleReadCompletionNotification, reader);
  reader.readInBackgroundAndNotify;

  job = { task: task, name: name, reader: reader, output: $.NSMutableData.data };
  busy = true;
  ui.spinner.startAnimation(NIL);
  setStatus(name ? 'Applying ' + name + '...' : 'Removing the custom theme...');
  showCurrent();
  print('');
  task.launch;
}

// Text written by "Apply UpNote Theme.command" so far, as lines.
function jobLines() {
  const s = $.NSString.alloc.initWithDataEncoding(job.output, $.NSUTF8StringEncoding);
  return s.isNil() ? [] : ObjC.unwrap(s).split('\n').map((l) => l.trim()).filter((l) => l);
}

function onOutput(notification) {
  const data = notification.userInfo.objectForKey($.NSFileHandleNotificationDataItem);
  if (Number(data.length) === 0) { finishJob(); return; }       // end of output: it finished
  $.NSFileHandle.fileHandleWithStandardError.writeData(data);   // copy to the Terminal window
  job.output.appendData(data);
  const lines = jobLines().filter((l) => !l.startsWith('Theme: '));   // the status bar already names the theme
  if (lines.length) setStatus(lines[lines.length - 1].replace(/^ERROR: /, ''));
  job.reader.readInBackgroundAndNotify;
}

function finishJob() {
  $.NSNotificationCenter.defaultCenter.removeObserverNameObject(
    inbox, $.NSFileHandleReadCompletionNotification, job.reader);
  job.task.waitUntilExit;
  const ok = Number(job.task.terminationStatus) === 0;
  const name = job.name;
  const lines = jobLines();
  const text = lines.join('\n');
  job = null;
  busy = false;
  ui.spinner.stopAnimation(NIL);

  if (!ok) {
    const error = lines.filter((l) => l.startsWith('ERROR: ')).pop();
    fail(name, error ? error.slice(7) : (lines.pop() || 'Unknown error - see the Terminal window.'));
  } else if (name) {
    setStatus(text.includes('nothing to do')
      ? name + ' is already applied - nothing changed.'
      : 'Applied ' + name + '.' + (text.includes('Open Anyway')
        ? ' If macOS asks whether to open the changed UpNote, click "Open Anyway".' : ''));
  } else {
    setStatus(text.includes('nothing to remove')
      ? 'No custom theme to remove - nothing changed.'
      : "Custom theme removed - UpNote has its original look.");
  }
  showCurrent();   // the current theme is read back from upnote-settings.txt
}

function fail(name, message) {
  const title = name ? 'Theme not applied' : 'Theme not removed';
  setStatus(title + ': ' + message);
  showCurrent();
  if (message.startsWith('Cancelled')) return;   // the password dialog was cancelled - no need to tell
  const alert = $.NSAlert.alloc.init;
  alert.alertStyle = ALERT_CRITICAL;
  alert.messageText = $(title);
  alert.informativeText = $(message);
  alert.runModal;   // waits for OK
}

function print(text) {
  $.NSFileHandle.fileHandleWithStandardError.writeData($(text + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
}

// ---------------------------------------------------------------------------
// Building the window
// ---------------------------------------------------------------------------

function label(text, x, y, w, h, resize) {
  const field = $.NSTextField.labelWithString($(text));
  field.setFrame($.NSMakeRect(x, y, w, h));
  field.autoresizingMask = resize;
  return field;
}

function button(title, x, y, resize) {
  const b = $.NSButton.buttonWithTitleTargetAction($(title), inbox, 'addObject:');   // a click adds the button to the inbox
  b.setFrame($.NSMakeRect(x, y, 110, 32));
  b.autoresizingMask = resize;
  return b;
}

function buildWindow() {
  const W = 1100, H = 700, STATUS_H = 26, BAR_H = 64, LIST_W = 360;

  const win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer(
    $.NSMakeRect(0, 0, W, H), WINDOW_STYLE, BACKING_BUFFERED, false);
  win.title = $('UpNote Theme Patcher');
  win.contentMinSize = $.NSMakeSize(640, 420);
  win.releasedWhenClosed = false;
  ui.window = win;
  const content = win.contentView;

  // Status bar (bottom)
  ui.status = label('', 12, 5, W - 50, 16, RESIZE.width | RESIZE.maxY);
  ui.status.lineBreakMode = 4;   // cut off long text at the end
  content.addSubview(ui.status);
  ui.spinner = $.NSProgressIndicator.alloc.initWithFrame($.NSMakeRect(W - 28, 5, 16, 16));
  ui.spinner.style = 1;          // spinning
  ui.spinner.controlSize = 1;    // small
  ui.spinner.displayedWhenStopped = false;
  ui.spinner.autoresizingMask = RESIZE.minX | RESIZE.maxY;
  content.addSubview(ui.spinner);
  const line = $.NSBox.alloc.initWithFrame($.NSMakeRect(0, STATUS_H, W, 1));
  line.boxType = 2;              // separator
  line.autoresizingMask = RESIZE.width | RESIZE.maxY;
  content.addSubview(line);

  // Bottom bar: current theme, Remove, Reapply ... theme mode, Apply
  const buttonY = STATUS_H + (BAR_H - 32) / 2;
  ui.current = label('', 14, STATUS_H + 10, LIST_W - 30, 40, RESIZE.maxY);
  ui.current.maximumNumberOfLines = 2;
  ui.current.lineBreakMode = 5;  // cut off long paths in the middle
  content.addSubview(ui.current);
  ui.remove = button('Remove', LIST_W + 16, buttonY, RESIZE.maxY);
  ui.reapply = button('Reapply', LIST_W + 136, buttonY, RESIZE.maxY);
  ui.apply = button('Apply', W - 126, buttonY, RESIZE.minX | RESIZE.maxY);
  ui.apply.keyEquivalent = $('\r');   // Return applies the selected theme
  // Left of Apply: which UpNote appearance (light or dark mode) the selected
  // theme is for. layoutBar() sets its left edge; it widens with the window.
  ui.mode = label('', W - 336, buttonY + 8, 200, 17, RESIZE.width | RESIZE.maxY);
  ui.mode.alignment = 1;         // right-aligned, next to Apply
  ui.mode.lineBreakMode = 4;     // cut off at the end if the window is narrow
  content.addSubview(ui.mode);
  content.addSubview(ui.remove);
  content.addSubview(ui.reapply);
  content.addSubview(ui.apply);

  // Left: theme list. Right: screenshot, or a note when there is none.
  const top = STATUS_H + BAR_H, listH = H - top;
  ui.split = $.NSSplitView.alloc.initWithFrame($.NSMakeRect(0, top, W, listH));
  ui.split.vertical = true;
  ui.split.dividerStyle = 2;     // thin
  ui.split.autoresizingMask = RESIZE.width | RESIZE.height;

  // The list shows the theme names through an array controller, a ready-made
  // AppKit object, so no code of ours needs to run while the list draws.
  ui.themes = $.NSArrayController.alloc.initWithContent($(themes.map((name) => ({ name: name }))));
  const scroll = $.NSScrollView.alloc.initWithFrame($.NSMakeRect(0, 0, LIST_W, listH));
  scroll.hasVerticalScroller = true;
  ui.table = $.NSTableView.alloc.initWithFrame(scroll.bounds);
  const column = $.NSTableColumn.alloc.initWithIdentifier($('theme'));
  column.width = LIST_W;
  column.editable = false;
  column.bindToObjectWithKeyPathOptions($('value'), ui.themes, $('arrangedObjects.name'), NIL);
  ui.table.addTableColumn(column);
  ui.table.headerView = NIL;
  ui.table.columnAutoresizingStyle = 1;   // the one column fills the width
  ui.table.rowHeight = 22;
  ui.table.target = inbox;
  ui.table.doubleAction = 'addObject:';   // a double-click adds the list to the inbox
  scroll.documentView = ui.table;

  const right = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, W - LIST_W, listH));
  ui.picture = $.NSImageView.alloc.initWithFrame($.NSMakeRect(16, 16, W - LIST_W - 32, listH - 32));
  ui.picture.imageScaling = IMAGE_SCALE_TO_FIT;
  ui.picture.autoresizingMask = RESIZE.width | RESIZE.height;
  right.addSubview(ui.picture);
  ui.noPicture = label('', 16, listH / 2 - 10, W - LIST_W - 32, 20,
    RESIZE.width | RESIZE.minY | RESIZE.maxY);
  ui.noPicture.alignment = 2;    // centered
  ui.noPicture.textColor = $.NSColor.secondaryLabelColor;
  right.addSubview(ui.noPicture);

  ui.split.addSubview(scroll);
  ui.split.addSubview(right);
  ui.split.setHoldingPriorityForSubviewAtIndex(260, 0);   // the list keeps its width when the window is resized
  content.addSubview(ui.split);
  ui.split.adjustSubviews;
  ui.split.setPositionOfDividerAtIndex(LIST_W, 0);
  layoutBar();
}

function buildMenu() {
  // Without a menu bar, Cmd+W and Cmd+Q do nothing.
  const bar = $.NSMenu.alloc.init;
  const item = $.NSMenuItem.alloc.init;
  const menu = $.NSMenu.alloc.init;
  menu.addItem($.NSMenuItem.alloc.initWithTitleActionKeyEquivalent($('Close Window'), 'performClose:', $('w')));
  ui.quit = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent($('Quit UpNote Theme Patcher'), 'addObject:', $('q'));
  ui.quit.target = inbox;
  menu.addItem(ui.quit);
  item.submenu = menu;
  bar.addItem(item);
  $.NSApp.mainMenu = bar;
}

// ---------------------------------------------------------------------------
// Main loop: pass mouse and keyboard events to the window, then handle what
// arrived in the inbox. Ends when the window is closed.
// ---------------------------------------------------------------------------

function handle(item) {
  if (item.isEqual(ui.apply) || item.isEqual(ui.table)) {
    if (selectedName()) startJob(selectedName());
  } else if (item.isEqual(ui.reapply)) {
    if (currentTheme()) startJob(currentTheme());
  } else if (item.isEqual(ui.remove)) {
    startJob('');
  } else if (item.isEqual(ui.quit)) {
    if (!busy) ui.window.close;
  } else if (job && item.isKindOfClass($.NSNotification)) {
    onOutput(item);
  }
}

function run(argv) {
  [ENGINE, THEMES_DIR, SETTINGS_FILE, APP] = argv;
  RESTART = argv[4] !== '0';

  $.NSApplication.sharedApplication;
  $.NSApp.setActivationPolicy(0);   // a normal app with a window and a Dock icon
  $.NSApp.applicationIconImage = $.NSWorkspace.sharedWorkspace.iconForFile($(APP));
  themes = listThemes();
  buildWindow();
  buildMenu();
  $.NSApp.finishLaunching;

  if (themes.length) {
    const at = Math.max(themes.indexOf(currentTheme()), 0);   // select the current theme, if it's in the list
    ui.table.selectRowIndexesByExtendingSelection($.NSIndexSet.indexSetWithIndex(at), false);
    ui.table.scrollRowToVisible(at);
    setStatus(themes.length + ' themes in ' + THEMES_DIR);
  } else {
    setStatus('No .css files found in ' + THEMES_DIR);
  }
  showScreenshot();
  showCurrent();

  ui.window.center;
  ui.window.makeKeyAndOrderFront(NIL);
  ui.window.makeFirstResponder(ui.table);
  $.NSApp.activateIgnoringOtherApps(true);   // in front of the Terminal window

  let shownRow = Number(ui.table.selectedRow), shownWidth = listWidth();
  while (ui.window.isVisible || ui.window.isMiniaturized || busy) {   // a minimized window counts as open
    const event = $.NSApp.nextEventMatchingMaskUntilDateInModeDequeue(
      ANY_EVENT, $.NSDate.dateWithTimeIntervalSinceNow(0.1), $.NSDefaultRunLoopMode, true);
    if (!event.isNil()) $.NSApp.sendEvent(event);

    while (Number(inbox.count) > 0) {
      const item = inbox.objectAtIndex(0);
      inbox.removeObjectAtIndex(0);
      handle(item);
    }
    const row = Number(ui.table.selectedRow);
    if (row !== shownRow) { shownRow = row; showScreenshot(); showCurrent(); }
    if (listWidth() !== shownWidth) { shownWidth = listWidth(); layoutBar(); }
  }
}
