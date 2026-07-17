unit DmxWin;
{ tvDMX-FP: ready-made windows wrapping the browse grid and the hex view.

  The modern equivalent of tvDMX's StdDMX TDmxViewer / TDmxWindow: instead of
  hand-building a TWindow, shrinking a rect inside the frame, creating the view,
  and inserting it every time, one constructor does the wiring. The inner view
  is exposed (Browse / Hex) so callers can still reach it. }

{$mode objfpc}{$H-}

interface

uses
  Objects, Drivers, Views, DmxTempl, DmxData, DmxView, DmxHex;

type
  { A window hosting a scrolling record-browse grid. }
  PDmxBrowseWindow = ^TDmxBrowseWindow;
  TDmxBrowseWindow = object(TWindow)
    Browse: PDmxBrowse;
    constructor Init(var Bounds: TRect; const ATitle: string; ANumber: Integer;
      ATmpl: TDmxTemplate; AData: TDmxData; const AHeader: string);
  end;

  { A window hosting the hex/ASCII view (viewer or editor). }
  PDmxHexWindow = ^TDmxHexWindow;
  TDmxHexWindow = object(TWindow)
    Hex: PDmxHexView;
    constructor Init(var Bounds: TRect; const ATitle: string; ANumber: Integer;
      AData: Pointer; ALen: Integer; AReadOnly: Boolean);
  end;

implementation

constructor TDmxBrowseWindow.Init(var Bounds: TRect; const ATitle: string;
  ANumber: Integer; ATmpl: TDmxTemplate; AData: TDmxData; const AHeader: string);
var R: TRect;
begin
  inherited Init(Bounds, ATitle, ANumber);
  Options := Options or ofTileable;
  GetClipRect(R);
  R.Grow(-1, -1);
  Browse := New(PDmxBrowse, Init(R, ATmpl, AData, AHeader));
  Insert(Browse);
end;

constructor TDmxHexWindow.Init(var Bounds: TRect; const ATitle: string;
  ANumber: Integer; AData: Pointer; ALen: Integer; AReadOnly: Boolean);
var R: TRect;
begin
  inherited Init(Bounds, ATitle, ANumber);
  Options := Options or ofTileable;
  GetClipRect(R);
  R.Grow(-1, -1);
  Hex := New(PDmxHexView, Init(R, AData, ALen));
  Hex^.ReadOnly := AReadOnly;
  Insert(Hex);
end;

end.
