unit fJump;

{$I GameOptions.inc}

interface

uses
  GI_MessageLoop;

type
  TfJump = class(TMessageLoopGI)
  private
    MovieStartTick: Cardinal;
    MovieTimer: PCallbackTimerGI;
    procedure RunTravel;
    procedure FinishArrival;
    function CheckPlayerAlive: Boolean;
    function StartMovie: Boolean;
    procedure AdvanceMovie(Timer: PCallbackTimerGI; UserData: PtrInt);
    procedure StopMovie;
  public
    RestoreOrdersOnArrival: Boolean;
    procedure OnOpen; override;
    procedure OnClose; override;
    procedure SelectMusic; override;
    procedure InitializeLayout; override;
  end;

implementation

uses
{$IFDEF NATIVE_SHUMERCS}
  ShuMercsNative,
{$ENDIF}
  GameDiagnostics,
  EC_Cache,
  EC_Struct,
  Classes,
  Types,
  GameSystem,
  Globals,
  GlobalsV,
  GR_Main,
  GR_Music,
  GI_XviD,
  EC_Str,
  aPlayer,
  aShip,
  aGalaxy,
  aRuins,
  aScript,
  aItem,
  aGalaxyStruct,
  ThreadCalc,
  aCalc,
  fLoad,
  fStarMap,
  fRuinsTalk;

procedure TfJump.InitializeLayout;
begin
  inherited InitializeLayout;
  LogGameMessage(gllDebug, 'ui', 'Initializing layout fJump');
  ViewportRect := Classes.Rect(0, 0, GameScreenWidth, GameScreenHeight);
  with GetByName('') do
  begin
    SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
    FindByNameRecursive('Film').SetSize(Classes.Point(GameScreenWidth, GameScreenHeight));
  end;
  RestoreOrdersOnArrival := False;
end;

procedure TfJump.OnOpen;
begin
  if not CheckPlayerAlive then
    Exit;
  RunGlobalScriptsForContext(GetPlayer.CurrentStar, 2);
  if not StartMovie then
    RunTravel;
end;

procedure TfJump.OnClose;
begin
  StopMovie;
end;

function TfJump.CheckPlayerAlive: Boolean;
begin
  Result := (GetPlayer <> nil) and (GetPlayer.GetHull.HullPoints > 0);
  if not Result then
  begin
    RestoreOrdersOnArrival := False;
    RequestedScreenId := screenGameEnd;
    RequestClose(1);
  end;
end;

procedure TfJump.RunTravel;
var
  PreviousStar: TStar;
  Arrived: Boolean;
begin
  if not CheckPlayerAlive then
    Exit;
  if not GetPlayer.InHyperspace and not GetPlayer.IsDockedToShip then
  begin
    FinishArrival;
    Exit;
  end;

  // Keep the last frame on screen and start each simulation job as soon as the previous one finishes.
  while (ExitCode = 0) and (GR_WinMessage(nil) <> 0) do
  begin
    if not TurnCalculationThread.WaitForIdle(16) then
      Continue;
    if not CheckPlayerAlive then
      Exit;
    if TurnCalculationPhase = tcpGalaxyFinished then
    begin
      QueuePlayerStarTurnCalculation;
      Continue;
    end;

    if GetPlayer.IsDockedToShip then
      Arrived := (GetPlayer.DockedTo.Order <> soTeleport)
          and (((GetPlayer.DockedTo as TRuins).FlyToStar = GetPlayer.DockedTo.CurrentStar)
              or ((GetPlayer.DockedTo as TRuins).FlyToStar = nil))
    else
      Arrived := not (GetPlayer.Order in [soJump, soJumpHole, soTeleport])
          or ((GetPlayer.Order = soJumpHole) and (GetPlayer.OrderStateData = HoleExitOrderState));
    if Arrived then
    begin
      if not GetPlayer.IsDockedToShip then
      begin
        SpaceViewPosition := GetPlayer.Position;
        StarMapScreen.SetMapCenterManually(TruncatePointF(SpaceViewPosition));
        StarMapScreen.ResumeMode := smrTurnFilm;
      end;
      QueueGalaxyTurnCalculation;
      FinishArrival;
      Exit;
    end;

    Galaxy.ClearJumpGates;
    PreviousStar := PlayerStar;
    PlayerStar := GetPlayer.CurrentStar;
    PlayerStar.RebuildShipMovementPaths;
    if PreviousStar <> PlayerStar then
      PreviousStar.RebuildShipMovementPaths;
    if (Cardinal(GetPlayer.OrderStateData) and $FFFF) = 1 then
    begin
      PruneExpiredPersistentPlayerMessages;
      RunGlobalScriptsForContext(GetPlayer.CurrentStar, 3);
    end;
    Galaxy.GenerateSpaceBackground(GetPlayer.CurrentStar.BackgroundImage);
    QueueGalaxyTurnCalculation;
  end;
  RequestClose(1);
end;

procedure TfJump.FinishArrival;
var
  Loads: TList;
begin
  EvictStarAndBackgroundCaches;
  Loads := TList.Create;
  QueueSpaceLoadingAssets(Loads, RootUiObject);
  if Loads.Count > 0 then
    CacheLoader.SetPendingLoads(Loads, True)
  else
    Loads.Free;

  while not CacheLoader.WaitForIdle(16) or not TurnCalculationThread.WaitForIdle(16) do
    if GR_WinMessage(nil) = 0 then
    begin
      RequestClose(1);
      Exit;
    end;
  if not CheckPlayerAlive then
    Exit;
  if GetPlayer.IsDockedToShip then
  begin
    RuinsTalkScreen.ShowArrivalVideo := True;
    RequestedScreenId := screenRuinsTalk;
  end
  else
  begin
    RequestedScreenId := screenStarMap;
    if RestoreOrdersOnArrival then
    begin
      StarMapScreen.ResumeMode := smrOrders;
      SpaceViewPosition := GetPlayer.Position;
    end;
  end;
  RestoreOrdersOnArrival := False;
  RequestClose(1);
end;

function TfJump.StartMovie: Boolean;
var
  Movie: TxvidGI;
  MovieConfig, MoviePath: WideString;
begin
  Result := False;
  if SkipVideo or not GetPlayer.IsDockedToShip then
    Exit;
  if (GetPlayer.DockedTo.TypeId = rstMilitaryBase)
{$IFDEF NATIVE_SHUMERCS}
      or RenovationRelocating(GetPlayer.DockedTo)
{$ENDIF}
      then
    MovieConfig := LanguageDataConfig.GetParamByPathOrMarker('FormRuins.WB.HyperJumpVideo')
  else if GetPlayer.DockedTo.TypeId = rstDominion then
    MovieConfig := LanguageDataConfig.GetParamByPathOrMarker('FormRuins.CB.HyperJumpVideo')
  else
    Exit;
  MoviePath := ExtractDelimitedPartW(MovieConfig, 0, ',');
  Movie := GetByName('Film') as TxvidGI;
  if not Movie.ImageOpen(MoviePath, True) then
    Exit;
  SetCursorActive(False);
  Movie.SetActive(True);
  if MusicEnabled and (CountDelimitedPartsW(MovieConfig, ',') > 1) then
  begin
    MusicManager.StopImmediately;
    MusicManager.PlayCategory(ExtractDelimitedPartW(MovieConfig, 1, ','));
  end;
  MovieStartTick := GameTickCount;
  MovieTimer := ScheduleCallbackTimer(5, 5, AdvanceMovie);
  Result := True;
end;

procedure TfJump.AdvanceMovie(Timer: PCallbackTimerGI; UserData: PtrInt);
begin
  if (GetByName('Film') as TxvidGI).SetPlaybackTime(GameTickCount - MovieStartTick) then
  begin
    StopMovie;
    RunTravel;
  end;
end;

procedure TfJump.StopMovie;
begin
  if MovieTimer <> nil then
  begin
    CancelCallbackTimer(MovieTimer);
    MovieTimer := nil;
    if MusicEnabled then
      MusicManager.StopImmediately;
  end;
  with GetByName('Film') as TxvidGI do
  begin
    ImageClose;
    SetActive(False);
  end;
end;

procedure TfJump.SelectMusic;
begin
end;

end.
