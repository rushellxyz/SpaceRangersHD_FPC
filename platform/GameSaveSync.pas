unit GameSaveSync;

{$MODE OBJFPC}
{$H+}

interface

procedure StartGameSaveSync(const UserDirectory: UnicodeString);
procedure StopGameSaveSync;
function GameSaveSyncCode: string;

implementation

uses
  Classes, GameDiagnostics, GameSystem, Math, SHA1, SysUtils;

const
  SyncPort = 10255;
  CodeRange = 1000000;
  MaxSaveSize = 256 * 1024 * 1024;
  MaxSaves = 4096;
  BufferSize = 65536;
  InvalidHandle = PtrInt(-1);
{$IFDEF MSWINDOWS}
  SyncLibrary = 'okgf.dll';
{$ELSE}
  SyncLibrary = 'okgf';
{$ENDIF}

function sr_sync_random(Buffer: Pointer; Length: Integer): Integer; cdecl; external SyncLibrary;
function sr_sync_listen(Port: Word; out Error: Integer): PtrInt; cdecl; external SyncLibrary;
procedure sr_sync_close_socket(Handle: PtrInt; Listener: Integer); cdecl; external SyncLibrary;
function sr_sync_accept(Handle: PtrInt): PtrInt; cdecl; external SyncLibrary;
function sr_sync_wait(Handle: PtrInt; Writing: Integer): Integer; cdecl; external SyncLibrary;
function sr_sync_transfer(Handle: PtrInt; Buffer: Pointer; Size, Writing: Integer): Integer; cdecl; external SyncLibrary;
procedure sr_sync_close_file(Handle: PtrInt); cdecl; external SyncLibrary;
function sr_sync_open_read(Path: PAnsiChar; out Size, Modified: Int64): PtrInt; cdecl; external SyncLibrary;
function sr_sync_create_file(Path: PAnsiChar): PtrInt; cdecl; external SyncLibrary;
function sr_sync_file_io(Handle: PtrInt; Buffer: Pointer; Size, Writing: Integer): Integer; cdecl; external SyncLibrary;
function sr_sync_rewind_file(Handle: PtrInt): Integer; cdecl; external SyncLibrary;
function sr_sync_finish_file(Handle: PtrInt; Modified: Int64): Integer; cdecl; external SyncLibrary;
function sr_sync_replace_file(Source, Destination: PAnsiChar): Integer; cdecl; external SyncLibrary;
procedure sr_sync_remove_file(Path: PAnsiChar); cdecl; external SyncLibrary;

type
  TSaveEntry = record
    Name, Hash: UTF8String;
    Modified, Size: Int64;
  end;

  TSaveSyncServer = class(TThread)
  private
    Listener, Client: PtrInt;
    Directory, Code, UploadSuffix: UTF8String;
    Deadline, NextCodeAttempt: QWord;
    procedure Transfer(Data: PByte; Count: SizeInt; Writing: Boolean);
    function ReadNumber(Bytes: Integer): QWord;
    procedure WriteNumber(Value: QWord; Bytes: Integer);
    function ReadText(Limit: Integer): UTF8String;
    procedure WriteText(const Value: UTF8String);
    procedure SendEntry(const Entry: TSaveEntry);
    function FindSave(const Name: UTF8String): UTF8String;
    function OpenSave(const Name: UTF8String; out Entry: TSaveEntry): PtrInt;
    procedure ListSaves;
    procedure Download(const Name, Expected: UTF8String);
    procedure Upload(const Name, Expected, Hash: UTF8String; Modified, Size: Int64);
    procedure Serve;
  protected
    procedure Execute; override;
  public
    constructor Create(const SaveDirectory: UnicodeString);
    destructor Destroy; override;
  end;

var
  Server: TSaveSyncServer;

function ValidName(const Name: UTF8String): Boolean;
var
  Ch: AnsiChar;
  WideName: UnicodeString;
begin
  WideName := UTF8Decode(Name);
  if (Length(Name) < 5) or (Length(Name) > 255) or (Trim(WideName) <> WideName)
      or (Name[1] = '.') or not SameText(ExtractFileExt(WideName), UnicodeString('.sav'))
      or (UTF8Encode(WideName) <> Name) then
    Exit(False);
  for Ch in Name do
    if (Ch < #32) or (Ch in ['/', '\', ':', '<', '>', '"', '|', '?', '*', #127]) then
      Exit(False);
  Result := True;
end;

constructor TSaveSyncServer.Create(const SaveDirectory: UnicodeString);
var
  Bytes: array[0..5] of Byte;
  Value: Byte;
  CodeValue: Cardinal;
  Error: Integer;
begin
  inherited Create(True);
  Listener := InvalidHandle;
  Directory := UTF8Encode(IncludeTrailingPathDelimiter(SaveDirectory));
  // Reject the incomplete final range so each six-digit code is equally likely.
  repeat
    if sr_sync_random(@CodeValue, SizeOf(CodeValue)) = 0 then
      raise EInOutError.Create('Cannot generate save sync code');
  until QWord(CodeValue) < ((QWord(High(Cardinal)) + 1) div CodeRange) * CodeRange;
  Code := Format('%.6d', [CodeValue mod CodeRange]);
  if sr_sync_random(@Bytes, SizeOf(Bytes)) = 0 then
    raise EInOutError.Create('Cannot generate save sync upload identifier');
  for Value in Bytes do
    UploadSuffix := UploadSuffix + IntToHex(Value, 2);
  Listener := sr_sync_listen(SyncPort, Error);
  if Listener = InvalidHandle then
    raise EInOutError.CreateFmt('Cannot listen on port %d (socket error %d)', [SyncPort, Error]);
end;

destructor TSaveSyncServer.Destroy;
begin
  Terminate;
  inherited Destroy;
  if Listener <> InvalidHandle then
    sr_sync_close_socket(Listener, 1);
end;

procedure TSaveSyncServer.Transfer(Data: PByte; Count: SizeInt; Writing: Boolean);
var
  Done, Ready: Integer;
begin
  while Count > 0 do
  begin
    if Terminated or (GetTickCount64 >= Deadline) then
      raise EInOutError.Create('Sync connection timed out');
    Ready := sr_sync_wait(Client, Ord(Writing));
    if Ready = 0 then
      Continue;
    if Ready < 0 then
      raise EInOutError.Create('Cannot wait for sync connection');
    Done := sr_sync_transfer(Client, Data, Count, Ord(Writing));
    if Done = -2 then
      Continue;
    if Done <= 0 then
      raise EInOutError.Create('Sync connection closed');
    Inc(Data, Done);
    Dec(Count, Done);
  end;
end;

function TSaveSyncServer.ReadNumber(Bytes: Integer): QWord;
var
  Data: array[0..7] of Byte;
  I: Integer;
begin
  Transfer(@Data, Bytes, False);
  Result := 0;
  for I := 0 to Bytes - 1 do
    Result := (Result shl 8) or Data[I];
end;

procedure TSaveSyncServer.WriteNumber(Value: QWord; Bytes: Integer);
var
  Data: array[0..7] of Byte;
  I: Integer;
begin
  for I := Bytes - 1 downto 0 do
  begin
    Data[I] := Byte(Value);
    Value := Value shr 8;
  end;
  Transfer(@Data, Bytes, True);
end;

function TSaveSyncServer.ReadText(Limit: Integer): UTF8String;
var
  Size: QWord;
begin
  Size := ReadNumber(4);
  if Size > QWord(Limit) then
    raise EInOutError.Create('Invalid sync text length');
  SetLength(Result, Size);
  Transfer(PByte(Pointer(Result)), Size, False);
end;

procedure TSaveSyncServer.WriteText(const Value: UTF8String);
begin
  WriteNumber(Length(Value), 4);
  Transfer(PByte(Pointer(Value)), Length(Value), True);
end;

procedure TSaveSyncServer.SendEntry(const Entry: TSaveEntry);
begin
  WriteText(Entry.Name);
  WriteText(Entry.Hash);
  WriteNumber(Entry.Modified, 8);
  WriteNumber(Entry.Size, 8);
end;

function TSaveSyncServer.FindSave(const Name: UTF8String): UTF8String;
var
  Search: TUnicodeSearchRec;
begin
  Result := '';
  if FindFirst(UTF8Decode(Directory) + '*', faAnyFile, Search) <> 0 then
    Exit;
  try
    repeat
      if SameGamePathName(Search.Name, UTF8Decode(Name)) then
      begin
        if Result <> '' then
          raise EInOutError.Create('Duplicate save name: ' + Name);
        Result := UTF8Encode(Search.Name);
      end;
    until FindNext(Search) <> 0;
  finally
    FindClose(Search);
  end;
end;

procedure AccessSave(Handle: PtrInt; Buffer: PByte; Count: Integer; Writing: Boolean);
var
  Done: Integer;
begin
  while Count > 0 do
  begin
    Done := sr_sync_file_io(Handle, Buffer, Count, Ord(Writing));
    if Done <= 0 then
      raise EInOutError.Create('Could not transfer the complete save file');
    Inc(Buffer, Done);
    Dec(Count, Done);
  end;
end;

function TSaveSyncServer.OpenSave(const Name: UTF8String; out Entry: TSaveEntry): PtrInt;
var
  Context: TSHA1Context;
  Digest: TSHA1Digest;
  Buffer: array[0..BufferSize - 1] of Byte;
  Count: Integer;
  Remaining: Int64;
begin
  Result := sr_sync_open_read(PAnsiChar(Directory + Name), Entry.Size, Entry.Modified);
  if Result = InvalidHandle then
    raise EInOutError.Create('Cannot open save file: ' + Name);
  try
    if (Entry.Size <= 0) or (Entry.Size > MaxSaveSize) then
      raise EInOutError.Create('Invalid save size: ' + Name);
    SHA1Init(Context);
    Remaining := Entry.Size;
    while Remaining > 0 do
    begin
      Count := Min(Remaining, SizeOf(Buffer));
      AccessSave(Result, @Buffer, Count, False);
      SHA1Update(Context, Buffer, Count);
      Dec(Remaining, Count);
    end;
    SHA1Final(Context, Digest);
    Entry.Name := Name;
    Entry.Hash := SHA1Print(Digest);
    if sr_sync_rewind_file(Result) = 0 then
      raise EInOutError.Create('Cannot rewind save file: ' + Name);
  except
    sr_sync_close_file(Result);
    raise;
  end;
end;

procedure TSaveSyncServer.ListSaves;
var
  Search: TUnicodeSearchRec;
  Entries: array of TSaveEntry;
  Entry: TSaveEntry;
  Stream: PtrInt;
begin
  LockGameSaveFiles;
  try
    if FindFirst(UTF8Decode(Directory) + '*', faAnyFile, Search) = 0 then
    begin
      try
        repeat
          if ValidName(UTF8Encode(Search.Name)) and ((Search.Attr and (faDirectory or faSymLink)) = 0)
              and (Search.Size > 0) and (Search.Size <= MaxSaveSize) then
          begin
            if Length(Entries) >= MaxSaves then
              raise EInOutError.Create('Too many saves');
            Stream := OpenSave(UTF8Encode(Search.Name), Entry);
            sr_sync_close_file(Stream);
            Insert(Entry, Entries, Length(Entries));
          end;
        until FindNext(Search) <> 0;
      finally
        FindClose(Search);
      end;
    end;
  finally
    UnlockGameSaveFiles;
  end;
  WriteText('');
  WriteNumber(Length(Entries), 4);
  for Entry in Entries do
    SendEntry(Entry);
end;

procedure TSaveSyncServer.Download(const Name, Expected: UTF8String);
var
  Entry: TSaveEntry;
  Stream: PtrInt;
  Buffer: array[0..BufferSize - 1] of Byte;
  Actual: UTF8String;
  Count: Integer;
  Remaining: Int64;
begin
  LockGameSaveFiles;
  try
    Actual := FindSave(Name);
    if Actual = '' then
      raise EInOutError.Create('PC save changed; sync again');
    Stream := OpenSave(Actual, Entry);
  finally
    UnlockGameSaveFiles;
  end;
  try
    if Entry.Hash <> Expected then
      raise EInOutError.Create('PC save changed; sync again');
    WriteText('');
    SendEntry(Entry);
    Remaining := Entry.Size;
    while Remaining > 0 do
    begin
      Count := Min(Remaining, SizeOf(Buffer));
      AccessSave(Stream, @Buffer, Count, False);
      Transfer(@Buffer, Count, True);
      Dec(Remaining, Count);
    end;
  finally
    sr_sync_close_file(Stream);
  end;
end;

procedure TSaveSyncServer.Upload(const Name, Expected, Hash: UTF8String; Modified, Size: Int64);
var
  Temporary, Actual: UTF8String;
  FileHandle, Previous: PtrInt;
  Buffer: array[0..BufferSize - 1] of Byte;
  Context: TSHA1Context;
  Digest: TSHA1Digest;
  Entry: TSaveEntry;
  Count: Integer;
begin
  if (Size <= 0) or (Size > MaxSaveSize) or (Modified < 0) or (Modified > 253402300799999) then
    raise EInOutError.Create('Invalid save size or timestamp');
  if not ForceDirectories(UTF8Decode(Directory)) then
    raise EInOutError.Create('Cannot create PC save folder');
  Temporary := Directory + '.sync-upload-' + UploadSuffix;
  FileHandle := sr_sync_create_file(PAnsiChar(Temporary));
  if FileHandle = InvalidHandle then
    raise EInOutError.Create('Cannot create temporary PC save');
  try
    SHA1Init(Context);
    while Size > 0 do
    begin
      Count := Min(Size, SizeOf(Buffer));
      Transfer(@Buffer, Count, False);
      AccessSave(FileHandle, @Buffer, Count, True);
      SHA1Update(Context, Buffer, Count);
      Dec(Size, Count);
    end;
    SHA1Final(Context, Digest);
    if SHA1Print(Digest) <> Hash then
      raise EInOutError.Create('Save download checksum mismatch');
    if sr_sync_finish_file(FileHandle, Modified) = 0 then
      raise EInOutError.Create('Cannot finish writing PC save');
    // A closed temporary file can be renamed on Windows as well as Unix.
    sr_sync_close_file(FileHandle);
    FileHandle := InvalidHandle;
    LockGameSaveFiles;
    try
      Actual := FindSave(Name);
      if Actual <> '' then
      begin
        Previous := OpenSave(Actual, Entry);
        sr_sync_close_file(Previous);
        if Entry.Hash <> Expected then
          raise EInOutError.Create('PC save changed; sync again');
      end
      else
      begin
        if Expected <> '' then
          raise EInOutError.Create('PC save changed; sync again');
        Actual := Name;
      end;
      if sr_sync_replace_file(PAnsiChar(Temporary), PAnsiChar(Directory + Actual)) = 0 then
        raise EInOutError.Create('Cannot replace PC save: ' + Name);
    finally
      UnlockGameSaveFiles;
    end;
  finally
    if FileHandle <> InvalidHandle then
      sr_sync_close_file(FileHandle);
    sr_sync_remove_file(PAnsiChar(Temporary));
  end;
  WriteText('');
end;

procedure TSaveSyncServer.Serve;
var
  Command: QWord;
  EnteredCode, Name, Expected, Hash: UTF8String;
  Modified, Size: Int64;
begin
  if ReadText(16) <> 'RANGERS-SYNC-1' then
    raise EInOutError.Create('Incompatible save sync version');
  EnteredCode := ReadText(32);
  if GetTickCount64 < NextCodeAttempt then
    raise EInOutError.Create('Wait a second before retrying the sync code');
  if EnteredCode <> Code then
  begin
    NextCodeAttempt := GetTickCount64 + 1000;
    raise EInOutError.Create('Invalid PC sync code');
  end;
  Deadline := GetTickCount64 + 120000;
  Command := ReadNumber(1);
  if Command = 1 then
  begin
    ListSaves;
    Exit;
  end;
  Name := ReadText(255);
  Expected := ReadText(40);
  if not ValidName(Name) then
    raise EInOutError.Create('Invalid save name');
  case Command of
    2: Download(Name, Expected);
    3:
      begin
        Hash := ReadText(40);
        Modified := Int64(ReadNumber(8));
        Size := Int64(ReadNumber(8));
        // Acknowledge before the client starts streaming bytes.
        WriteText('');
        Upload(Name, Expected, Hash, Modified, Size);
      end;
    else raise EInOutError.Create('Unknown sync request');
  end;
end;

procedure TSaveSyncServer.Execute;
begin
  while not Terminated do
  begin
    if sr_sync_wait(Listener, 0) <= 0 then
      Continue;
    Client := sr_sync_accept(Listener);
    if Client = InvalidHandle then
      Continue;
    try
      Deadline := GetTickCount64 + 5000;
      try
        Serve;
      except
        on E: Exception do
          try
            WriteText(E.Message);
          except
            // A disconnected client has nothing left to receive.
          end;
      end;
    finally
      sr_sync_close_socket(Client, 0);
    end;
  end;
end;

procedure StartGameSaveSync(const UserDirectory: UnicodeString);
begin
  try
    Server := TSaveSyncServer.Create(NativeGamePath(IncludeTrailingPathDelimiter(UserDirectory) + 'Save'));
    Server.Start;
    LogGameMessage(gllInfo, 'sync', 'Save sync port 10255, code ' + Server.Code);
    if TextRec(Output).Handle >= 0 then
    begin
      {$I-}
      Writeln('Save sync port 10255, code ', Server.Code);
      IOResult;
      {$I+}
    end;
  except
    on E: Exception do
      LogGameMessage(gllWarning, 'sync', 'Cannot start save sync: ' + E.Message);
  end;
end;

procedure StopGameSaveSync;
begin
  FreeAndNil(Server);
end;

function GameSaveSyncCode: string;
begin
  Result := '';
  if Server <> nil then
    Result := Server.Code;
end;

end.
