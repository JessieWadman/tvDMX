unit ConMouse;
{ Make the mouse actually work under FreeVision on a modern Windows console.

  FPC's SysInitMouse sets ENABLE_MOUSE_INPUT, but neither FPC nor FreeVision
  clears ENABLE_QUICK_EDIT_MODE. On current Windows consoles QuickEdit is on by
  default and swallows mouse clicks for text selection, so the app never sees
  them. Clearing QuickEdit (and setting ENABLE_EXTENDED_FLAGS, required to
  change it) plus ENABLE_MOUSE_INPUT lets the events through.

  Call EnableConsoleMouse AFTER the application (and thus FreeVision's own
  console-mode setup) has initialised, so this wins. }

{$mode objfpc}{$H-}

interface

procedure EnableConsoleMouse;

implementation

{$IFDEF WINDOWS}
uses
  Windows;

const
  ENABLE_MOUSE_INPUT_     = $0010;
  ENABLE_WINDOW_INPUT_    = $0008;
  ENABLE_QUICK_EDIT_MODE_ = $0040;
  ENABLE_EXTENDED_FLAGS_  = $0080;

procedure EnableConsoleMouse;
var
  h: THandle;
  mode: DWORD;
begin
  h := GetStdHandle(STD_INPUT_HANDLE);
  if h = INVALID_HANDLE_VALUE then Exit;
  if not GetConsoleMode(h, mode) then Exit;
  mode := (mode or ENABLE_MOUSE_INPUT_ or ENABLE_WINDOW_INPUT_ or ENABLE_EXTENDED_FLAGS_)
          and (not ENABLE_QUICK_EDIT_MODE_);
  SetConsoleMode(h, mode);
end;

{$ELSE}
procedure EnableConsoleMouse;
begin
  { nothing to do on non-Windows platforms }
end;
{$ENDIF}

end.
