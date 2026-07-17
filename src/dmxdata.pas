unit DmxData;
{ tvDMX-FP: a growable, fixed-record-size data store with disk persistence.

  Records are flat, fixed-size byte buffers (laid out by a TDmxTemplate), so the
  on-disk format is simply the records back to back - trivially portable. }

{$mode objfpc}{$H-}

interface

uses
  SysUtils, Classes;

type
  TDmxData = class
  private
    FBuf: PByte;
    FCount: Integer;
    FCap: Integer;
    FRecSize: Integer;
    procedure EnsureCap(need: Integer);
  public
    constructor Create(ARecSize: Integer);
    destructor Destroy; override;
    property Count: Integer read FCount;
    property RecSize: Integer read FRecSize;
    function Rec(i: Integer): Pointer;         { pointer to record i }
    function Base: Pointer;                     { start of the whole buffer }
    function TotalBytes: Integer;               { Count * RecSize }
    function Append: Integer;                   { add a blank record; returns index }
    function InsertAt(i: Integer): Integer;     { insert a blank record before i }
    procedure DeleteAt(i: Integer);
    procedure Clear;
    procedure LoadFromFile(const FileName: string);
    procedure SaveToFile(const FileName: string);
  end;

implementation

constructor TDmxData.Create(ARecSize: Integer);
begin
  inherited Create;
  FRecSize := ARecSize;
  FBuf := nil;
  FCount := 0;
  FCap := 0;
end;

destructor TDmxData.Destroy;
begin
  if FBuf <> nil then FreeMem(FBuf);
  inherited Destroy;
end;

procedure TDmxData.EnsureCap(need: Integer);
var newCap: Integer;
begin
  if need <= FCap then Exit;
  newCap := FCap;
  if newCap = 0 then newCap := 16;
  while newCap < need do newCap := newCap * 2;
  ReAllocMem(FBuf, newCap * FRecSize);
  FCap := newCap;
end;

function TDmxData.Rec(i: Integer): Pointer;
begin
  if (i < 0) or (i >= FCount) then Exit(nil);
  Result := FBuf + i * FRecSize;
end;

function TDmxData.Base: Pointer;
begin
  Result := FBuf;
end;

function TDmxData.TotalBytes: Integer;
begin
  Result := FCount * FRecSize;
end;

function TDmxData.Append: Integer;
begin
  EnsureCap(FCount + 1);
  FillChar((FBuf + FCount * FRecSize)^, FRecSize, 0);
  Result := FCount;
  Inc(FCount);
end;

function TDmxData.InsertAt(i: Integer): Integer;
begin
  if i < 0 then i := 0;
  if i >= FCount then Exit(Append);
  EnsureCap(FCount + 1);
  { shift records [i..] up by one }
  Move((FBuf + i * FRecSize)^, (FBuf + (i + 1) * FRecSize)^, (FCount - i) * FRecSize);
  FillChar((FBuf + i * FRecSize)^, FRecSize, 0);
  Inc(FCount);
  Result := i;
end;

procedure TDmxData.DeleteAt(i: Integer);
begin
  if (i < 0) or (i >= FCount) then Exit;
  if i < FCount - 1 then
    Move((FBuf + (i + 1) * FRecSize)^, (FBuf + i * FRecSize)^, (FCount - i - 1) * FRecSize);
  Dec(FCount);
end;

procedure TDmxData.Clear;
begin
  FCount := 0;
end;

procedure TDmxData.LoadFromFile(const FileName: string);
var
  fs: TFileStream;
  n: Integer;
begin
  FCount := 0;
  if not FileExists(FileName) then Exit;
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    n := fs.Size div FRecSize;
    EnsureCap(n);
    if n > 0 then fs.ReadBuffer(FBuf^, n * FRecSize);
    FCount := n;
  finally
    fs.Free;
  end;
end;

procedure TDmxData.SaveToFile(const FileName: string);
var fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if FCount > 0 then fs.WriteBuffer(FBuf^, FCount * FRecSize);
  finally
    fs.Free;
  end;
end;

end.
