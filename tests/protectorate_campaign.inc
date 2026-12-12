// Compiled by build_protectorate_probe.py only. Use a disposable Voyager profile.
procedure ProbeCampaign;
var
  Index, Mode, Territories, War: Integer;
  Mission, Saved: TScript;

  function Invoke(const Name: WideString; Arg: Integer = -1): Integer;
  var
    Fn, ReturnValue: TVarEC;
    C: TCodeEC;
  begin
    Fn := Mission.InitCode.LocalVar.GetVarNE(Name);
    if Fn = nil then
      Fn := Mission.TurnCode.LocalVar.GetVarNE(Name);
    if Fn = nil then
      raise Exception.Create('Missing HQ function ' + UTF8Encode(Name));
    C := TCodeEC.Create;
    ReturnValue := TVarEC.Create(vkInt);
    try
      C.CopyFromFast(Fn.AsFunction);
      if Name = 'ProtDipCoalWar' then
        C.LocalVar[0].SetString('Refuse')
      else if (Name = 'ProtStarDrop') or (Name = 'ProtStarMakeOurs') then
      begin
        C.LocalVar[0].SetDword(PtrUInt(GetPlayer.CurrentStar));
        if Name = 'ProtStarDrop' then
          C.LocalVar[1].SetInt(Arg);
      end
      else if Arg >= 0 then
        C.LocalVar[0].SetInt(Arg);
      C.LocalVar.NamedItems['result'].SetRef(ReturnValue);
      C.Run(ScriptProcess);
      Result := ReturnValue.GetInt;
    finally
      ReturnValue.Free;
      C.Free;
    end;
  end;

begin
  if (GetEnvironmentVariable('SR_PROBE_VOYAGER') <> '1') or (Galaxy.GenerationSeed <> 1576333282)
      or (Galaxy.CurrentTurn < 9793) or (Galaxy.CurrentTurn > 9799) then
    Exit;
  if (GetPlayer.CurrentStar = nil) or (GetPlayer.CurrentStar.Id <> 42) then
    raise Exception.Create('Voyager fixture requires system 42');
  for Index := 0 to Galaxy.Scripts.Count - 1 do
  begin
    Mission := Galaxy.Scripts[Index];
    if Pos('ShuMercsHQ', Mission.ScriptFileName) = 0 then
      Continue;
    Saved := CurrentScript;
    CurrentScript := Mission;
    try
      if (Invoke('ProtReady') <> 1) or (Invoke('ProtFactionOn') <> 1) then
        raise Exception.Create('Voyager HQ is not ready');
      case Galaxy.CurrentTurn of
        9793:
        begin
          if (Invoke('ProtMode') <> 0) or (Invoke('ProtTerrCount') <> 0) then
            raise Exception.Create('Expected an inactive Protectorate');
          Invoke('ProtFactionActivate', 1);
          Invoke('ProtStarMakeOurs');
        end;
        9794: Invoke('ProtDipCoalWar');
        9796: Invoke('ProtDipCoalPeace', 0);
        9797:
          if Invoke('ProtStarDrop', 0) <> 1 then
            raise Exception.Create('Coalition transfer failed');
      end;
      if Galaxy.CurrentTurn = 9795 then
      begin
        WriteLn('PROBE strength ', Invoke('ProtDipOurStrength'));
        WriteLn('PROBE border ships ', Invoke('ProtDipBorderStrength', 0));
      end;
      Mode := Invoke('ProtMode');
      Territories := Invoke('ProtTerrCount');
      War := Invoke('ProtDipCoalAtWar');
      WriteLn('PROBE turn ', Galaxy.CurrentTurn, ' mode ', Mode, ' territories ', Territories, ' war ', War,
          ' faction ', UTF8Encode(GetPlayer.CurrentStar.Status.CustomFaction));
      Flush(Output);
      if (War <> Ord((Galaxy.CurrentTurn = 9794) or (Galaxy.CurrentTurn = 9795))) or (Mode <> War + 1)
          or (Territories <> Ord(Galaxy.CurrentTurn < 9797))
          or ((GetPlayer.CurrentStar.Status.CustomFaction = 'Protectorate') <> (War = 1)) then
        raise Exception.Create('Unexpected Voyager campaign state');
      Exit;
    finally
      CurrentScript := Saved;
    end;
  end;
  raise Exception.Create('Voyager HQ script missing');
end;
