unit ZombieUnit;

{$mode ObjFPC}{$H+}

interface

uses
  Raylib, SysUtils, ModelEngine, Kraft, KraftConvert, RayMath, Math,
  r3d;

const
  ZOMBIE_IDLE_ANIM = 'Idle';
  ZOMBIE_RUN_ANIM = 'Run';
  ZOMBIE_ATTACK_ANIM = 'Idle_Attack';
  ZOMBIE_DEATH_ANIM = 'Death';
  ZOMBIE_HITREACT_ANIM = 'HitReact';

  Vector3Up: TVector3 = (x: 0.0; y: 1.0; z: 0.0);

type
  TZombieState = (
    zsIdle,
    zsChase,
    zsAttack,
    zsDead,
    zsHitReact
  );

  { TZombieActor }
  TZombieActor = class(TActionActor)
  private
    // === ДЕРЕВО АНИМАЦИЙ ===
    FAnimTree: TR3D_AnimationTree;
    FSwitchNode: PR3D_AnimationTreeNode;
    FSwitchParams: TR3D_SwitchNodeParams;
    FIdleNode, FRunNode, FAttackNode, FDeathNode, FHitReactNode: PR3D_AnimationTreeNode;

    // Состояние и AI
    FZombieState: TZombieState;
    FTarget: TModelActor;
    FHealth: single;
    FMaxHealth: single;
    FAttackDamage: single;

    FAttackCooldown: single;
    FAttackTimer: single;
    FDetectionRange: single;
    FChaseSpeed: single;
    FIsDead: boolean;
    FCanAttack: boolean;
    FIsInContactWithPlayer: boolean;

    // HitReact
    FHitReactPlaying: boolean;
    FHitReactTime: single;
    FHitReactDuration: single;

    // Death
    FDeathPlaying: boolean;
    FDeathTime: single;
    FDeathDuration: single;

    // Пауза после атаки
    FAttackPauseTimer: single;
    FAttackPauseDuration: single;
    FIsAttacking: boolean;

    // Для RayCast проверки видимости
    FLastKnownTargetPos: TVector3;
    FTargetLostTimer: single;

    // AI логика
    procedure UpdateAI(DeltaTime: single);
    procedure UpdateIdle(DeltaTime: single);
    procedure UpdateChase(DeltaTime: single);
    procedure UpdateAttack(DeltaTime: single);
    procedure UpdateHitReact(DeltaTime: single);
    procedure UpdateDeath(DeltaTime: single);
    function GetDistanceToTarget: single;
    procedure PerformAttack;
    procedure ScanForTarget;
    function CanSeeTarget: boolean;

    // Управление деревом анимаций
    procedure InitAnimationTree;
    procedure SetAnimTreeState(AStateIndex: integer);

  protected
    procedure DoBeforeUpdate(DeltaTime: single); override;
    procedure DoAfterUpdate(DeltaTime: single); override;
    procedure DoOnGroundChanged(NewOnGround: boolean); override;
    function GetMoveDirection(DeltaTime: single): TVector3; override;
    function IsJumpKeyPressed: boolean; override;

    // Отключаем прямое обновление анимации предком
    procedure UpdateAnimation(DeltaTime: single); override;

  public
    constructor Create(AModelPath: string; AParent: TModelEngine; ASize: TVector3);
    destructor Destroy; override;

    procedure SetTarget(ATarget: TModelActor);
    procedure SetState(ANewState: TZombieState);
    procedure TakeDamage(ADamage: single);
    procedure SetStats(AMaxHealth, AAttackDamage, AAttackRange, ADetectionRange, AChaseSpeed: single);
    procedure ResetState;

    // HitReact
    procedure ApplyHitReact;
    procedure PlayHitReact;

    // Death
    procedure ApplyDeath;
    procedure PlayDeath;

    procedure ZombieCollisionEnter(Sender, Other: TModelActor);
    procedure ZombieCollisionExit(Sender, Other: TModelActor);
    procedure ZombieCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);

    property ZombieState: TZombieState read FZombieState;
    property Health: single read FHealth;
    property MaxHealth: single read FMaxHealth;
    property IsDead: boolean read FIsDead;
    property Target: TModelActor read FTarget write SetTarget;

    property DetectionRange: single read FDetectionRange write FDetectionRange;
    property ChaseSpeed: single read FChaseSpeed write FChaseSpeed;
  end;

implementation
uses PlayerUnit;

constructor TZombieActor.Create(AModelPath: string; AParent: TModelEngine; ASize: TVector3);
begin
  inherited Create(AModelPath, AParent, ASize, 1.0, 0);

  FZombieState := zsIdle;
  FTarget := nil;
  FHealth := 100.0;
  FMaxHealth := 100.0;
  FAttackDamage := 10.0;

  FAttackCooldown := 1.5;
  FAttackTimer := 0.0;
  FDetectionRange := 15.0;
  FChaseSpeed := 5.0;
  FIsDead := False;
  FCanAttack := True;
  FIsInContactWithPlayer := False;
  FLastKnownTargetPos := Vector3Zero;
  FTargetLostTimer := 0.0;

  // HitReact
  FHitReactPlaying := False;
  FHitReactTime := 0.0;
  FHitReactDuration := 0.3;

  // Death
  FDeathPlaying := False;
  FDeathTime := 0.0;
  FDeathDuration := 2.0;

  // Пауза после атаки - 1 секунда
  FAttackPauseTimer := 0.0;
  FAttackPauseDuration := 1.0;  // <-- 1 секунда паузы
  FIsAttacking := False;

  WalkSpeed := 0;

  if Assigned(Shape) then
  begin
    Shape.Friction := 0.8;
    Shape.Restitution := 0.0;
    Shape.Density := 10.0;
  end;

  if Assigned(Body) then
  begin
    Body.Flags := Body.Flags + [krbfLockRotationAxisX, krbfLockRotationAxisZ];
    Body.LinearVelocityDamp := 0.5;
    Body.AngularVelocityDamp := 10.0;
    Body.GravityScale := 1.0;
    SetRotation(QuaternionIdentity);
  end;

  Self.CamLayer := R3D_LAYER_02;

  OnCollisionEnter := @ZombieCollisionEnter;
  OnCollisionExit := @ZombieCollisionExit;
  OnCollision := @ZombieCollision;

  InitAnimationTree;
end;

destructor TZombieActor.Destroy;
begin
  if FSwitchNode <> nil then
    R3D_UnloadAnimationTree(FAnimTree);
  inherited Destroy;
end;

procedure TZombieActor.InitAnimationTree;
var
  AnimParams: TR3D_AnimationNodeParams;
  AnimState: TR3D_AnimationState;
begin
  if not AnimationsLoaded then
  begin
    //WriteLn('[ZOMBIE] ERROR: Animations not loaded!');
    Exit;
  end;

 // WriteLn('[ZOMBIE] Initializing animation tree...');
  FAnimTree := R3D_LoadAnimationTreeEx(AnimationPlayer, 10, 10);

  AnimState := Default(TR3D_AnimationState);
  AnimState.speed := 1.0;
  AnimState.play := True;
  AnimState.loop := True;

  FillChar(AnimParams, SizeOf(AnimParams), 0);
  AnimParams.state := AnimState;
  AnimParams.looper := True;
  AnimParams.evalCallback := nil;
  AnimParams.evalUserData := nil;

  // Idle
  StrPCopy(AnimParams.name, ZOMBIE_IDLE_ANIM);
  FIdleNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  // Run
  StrPCopy(AnimParams.name, ZOMBIE_RUN_ANIM);
  FRunNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  // Attack
  StrPCopy(AnimParams.name, ZOMBIE_ATTACK_ANIM);
  FAttackNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  // Death
  AnimState.loop := False;
  AnimState.play := True;
  AnimState.speed := 1.0;
  AnimParams.state := AnimState;
  AnimParams.looper := False;
  StrPCopy(AnimParams.name, ZOMBIE_DEATH_ANIM);
  FDeathNode := R3D_CreateAnimationNodeEx(@FAnimTree, AnimParams, False);

  // HitReact
  AnimState.loop := True;
  AnimState.play := True;
  AnimState.speed := 1.0;
  AnimParams.state := AnimState;
  AnimParams.looper := False;
  StrPCopy(AnimParams.name, ZOMBIE_HITREACT_ANIM);
  FHitReactNode := R3D_CreateAnimationNodeEx(@FAnimTree, AnimParams, False);

  // Switch node
  FSwitchParams.synced := False;
  FSwitchParams.activeInput := 0;
  FSwitchParams.xFadeTime := 0.15;

  FSwitchNode := R3D_CreateSwitchNode(@FAnimTree, 5, FSwitchParams);

  if FSwitchNode <> nil then
  begin
    if FIdleNode <> nil then R3D_AddAnimationNode(FSwitchNode, FIdleNode, 0);
    if FRunNode <> nil then R3D_AddAnimationNode(FSwitchNode, FRunNode, 1);
    if FAttackNode <> nil then R3D_AddAnimationNode(FSwitchNode, FAttackNode, 2);
    if FDeathNode <> nil then R3D_AddAnimationNode(FSwitchNode, FDeathNode, 3);
    if FHitReactNode <> nil then R3D_AddAnimationNode(FSwitchNode, FHitReactNode, 4);

    R3D_AddRootAnimationNode(@FAnimTree, FSwitchNode);
    //WriteLn('[ZOMBIE] Animation tree initialized successfully');
  end;
end;

procedure TZombieActor.SetAnimTreeState(AStateIndex: integer);
begin
  if FSwitchNode = nil then Exit;
  if FSwitchParams.activeInput = AStateIndex then Exit;

  FSwitchParams.activeInput := AStateIndex;
  R3D_SetSwitchNodeParams(FSwitchNode, FSwitchParams);
end;

// ============================================================================
// HITREACT
// ============================================================================
procedure TZombieActor.ApplyHitReact;
begin
  if FHitReactPlaying then Exit;
  if FIsDead then Exit;
  if FDeathPlaying then Exit;

  PlayHitReact;
end;

procedure TZombieActor.PlayHitReact;
begin
  if FHitReactPlaying then Exit;
  if FIsDead then Exit;
  if FDeathPlaying then Exit;

  FHitReactPlaying := True;
  FHitReactTime := 0.0;
  SetState(zsHitReact);
  SetAnimTreeState(4);

  // Останавливаем движение при ударе
  WalkSpeed := 0;
  FIsAttacking := False;
  if Assigned(Body) then
    Body.LinearVelocity := Vec3ToKraft(Vector3Zero);
end;

procedure TZombieActor.UpdateHitReact(DeltaTime: single);
begin
  if not FHitReactPlaying then Exit;

  FHitReactTime := FHitReactTime + DeltaTime;

  if FHitReactTime >= FHitReactDuration then
  begin
    FHitReactPlaying := False;
    // Восстанавливаем состояние
    if FIsDead then
      SetState(zsDead)
    else if Assigned(FTarget) then
      SetState(zsChase)
    else
      SetState(zsIdle);
  end;
end;

// ============================================================================
// DEATH
// ============================================================================
procedure TZombieActor.ApplyDeath;
begin
  if FIsDead then Exit;
  if FDeathPlaying then Exit;

  PlayDeath;
end;

procedure TZombieActor.PlayDeath;
var Params: TR3D_AnimationNodeParams;
begin
  if FDeathPlaying then Exit;
  if FIsDead then Exit;

  FIsDead := True;
  FDeathPlaying := True;
  FDeathTime := 0.0;
  SetState(zsDead);

  SetAnimTreeState(3);

  if FDeathNode <> nil then
  begin
    Params := R3D_GetAnimationNodeParams(FDeathNode);
    Params.state.currentTime := 0.0;
    Params.state.play := True;
    R3D_SetAnimationNodeParams(FDeathNode, Params);
  end;

  // Останавливаем движение
  WalkSpeed := 0;
  FIsAttacking := False;
  if Assigned(Body) then
  begin
    Body.LinearVelocity := Vec3ToKraft(Vector3Zero);
    Body.GravityScale := 0;
    Body.Flags := Body.Flags + [krbfIslandStatic];
  end;

  // Сбрасываем цель
  FTarget := nil;
  FIsInContactWithPlayer := False;
end;

procedure TZombieActor.UpdateDeath(DeltaTime: single);
begin
  if not FDeathPlaying then Exit;

  FDeathTime := FDeathTime + DeltaTime;

  if FDeathTime >= FDeathDuration then
  begin
    // Можно добавить логику после смерти
  end;
end;

procedure TZombieActor.DoBeforeUpdate(DeltaTime: single);
begin
  if not FDeathPlaying then
  begin
    UpdateAI(DeltaTime);
  end;

  if FAttackTimer > 0 then
    FAttackTimer := FAttackTimer - DeltaTime;

  if FAttackPauseTimer > 0 then
    FAttackPauseTimer := FAttackPauseTimer - DeltaTime;
end;

procedure TZombieActor.DoAfterUpdate(DeltaTime: single);
begin
  if FSwitchNode <> nil then
    R3D_UpdateAnimationTree(@FAnimTree, DeltaTime);

  UpdateHitReact(DeltaTime);
  UpdateDeath(DeltaTime);
end;

procedure TZombieActor.UpdateAnimation(DeltaTime: single);
begin
  // Пустая - дерево анимаций обновляется в DoAfterUpdate
end;

procedure TZombieActor.DoOnGroundChanged(NewOnGround: boolean);
begin
  // Ничего не делаем
end;

// ============================================================================
// ДВИЖЕНИЕ - ОСТАНАВЛИВАЕМСЯ НА ВРЕМЯ ПАУЗЫ
// ============================================================================
function TZombieActor.GetMoveDirection(DeltaTime: single): TVector3;
var
  DirToTarget: TVector3;
  Distance: single;
begin
  Result := Vector3Zero;
  if FIsDead then Exit;
  if FDeathPlaying then Exit;
  if FHitReactPlaying then Exit;

  // НЕ двигаемся во время паузы после атаки
  if FAttackPauseTimer > 0 then
  begin
    WalkSpeed := 0;
    Exit;
  end;

  if Assigned(FTarget) and (FZombieState = zsChase) then
  begin
    DirToTarget := Vector3Subtract(FTarget.GetPosition, GetPosition);
    DirToTarget.y := 0;
    Distance := Vector3Length(DirToTarget);

    if Distance > 0.5 then
    begin
      Result := Vector3Normalize(DirToTarget);
      FTargetYaw := ArcTan2(Result.x, Result.z);
      WalkSpeed := FChaseSpeed;
    end
    else
    begin
      WalkSpeed := 0;
    end;
  end
  else
  begin
    WalkSpeed := 0;
  end;
end;

function TZombieActor.IsJumpKeyPressed: boolean;
begin
  Result := False;
end;

// ============================================================================
// АТАКА
// ============================================================================
procedure TZombieActor.PerformAttack;
var
  Player: TPlayerActor;
begin
  if not FCanAttack then Exit;
  if FAttackTimer > 0 then Exit;
  if not Assigned(FTarget) then Exit;
  if FIsDead then Exit;
  if FDeathPlaying then Exit;
  if FAttackPauseTimer > 0 then Exit;

  if FTarget is TPlayerActor then
  begin
    Player := TPlayerActor(FTarget);
    Player.PlayHitReact;
  end;

  //WriteLn('[ZOMBIE] ATTACK! Damage: ', FAttackDamage:0:1);

  FAttackTimer := FAttackCooldown;
  FCanAttack := False;
  FIsAttacking := True;

  if Assigned(Body) then
  begin
    Body.LinearVelocity := Vec3ToKraft(Vector3Zero);
  end;

  SetAnimTreeState(2);
end;

// ============================================================================
// ОБНОВЛЕНИЕ АТАКИ - ПОСЛЕ АТАКИ ПАУЗА И IDLE
// ============================================================================
procedure TZombieActor.UpdateAttack(DeltaTime: single);
var
  DirToTarget: TVector3;
  Distance: single;
  CanSee: boolean;
begin
  if not Assigned(FTarget) then
  begin
    if Vector3Distance(GetPosition, FLastKnownTargetPos) > 1.0 then
    begin
      FIsAttacking := False;
      SetState(zsChase);
      Exit;
    end;
    FIsInContactWithPlayer := False;
    FIsAttacking := False;
    SetState(zsIdle);
    Exit;
  end;

  Distance := GetDistanceToTarget;
  CanSee := CanSeeTarget;

  // Если игрок ушел далеко - выходим из атаки
  if not FIsInContactWithPlayer and ((Distance > 2.5) or not CanSee) then
  begin
    FIsAttacking := False;
    if CanSee and (Distance <= FDetectionRange) then
      SetState(zsChase)
    else
      SetState(zsIdle);
    Exit;
  end;

  // Анимация атаки
  if not FHitReactPlaying and not FDeathPlaying then
    SetAnimTreeState(2);

  // Поворачиваемся к цели
  DirToTarget := Vector3Subtract(FTarget.GetPosition, GetPosition);
  DirToTarget.y := 0;
  if Vector3Length(DirToTarget) > 0.1 then
  begin
    DirToTarget := Vector3Normalize(DirToTarget);
    FTargetYaw := ArcTan2(DirToTarget.x, DirToTarget.z);
  end;

  // Если атака завершена - начинаем паузу 1 секунду
  if FIsAttacking then
  begin
    // Проверяем что анимация атаки закончилась или прошло достаточно времени
    if FAttackTimer < (FAttackCooldown - 0.3) then  // примерно 0.3 сек длится анимация
    begin
      FIsAttacking := False;
      FAttackPauseTimer := FAttackPauseDuration; // Пауза 1 секунда
      SetState(zsIdle);  // Переходим в Idle на время паузы
    end;
  end;
end;

// ============================================================================
// ОБНОВЛЕНИЕ IDLE - ПРОВЕРКА ОКОНЧАНИЯ ПАУЗЫ
// ============================================================================
procedure TZombieActor.UpdateIdle(DeltaTime: single);
begin
  if not FHitReactPlaying and not FDeathPlaying then
    SetAnimTreeState(0);

  // Если пауза закончилась и есть цель - переходим в Chase
  if (FAttackPauseTimer <= 0) and Assigned(FTarget) and not FIsDead then
  begin
    SetState(zsChase);
  end;
end;

// ============================================================================
// ОБНОВЛЕНИЕ AI
// ============================================================================
procedure TZombieActor.UpdateAI(DeltaTime: single);
var
  Distance: single;
  CanSee: boolean;
begin
  if FIsDead then
  begin
    if FZombieState <> zsDead then
    begin
      SetState(zsDead);
      SetAnimTreeState(3);
    end;
    Exit;
  end;

  if FDeathPlaying then Exit;
  if FHitReactPlaying then Exit;

  // Во время паузы не обновляем AI, просто стоим
  if FAttackPauseTimer > 0 then
  begin
    if FZombieState <> zsIdle then
      SetState(zsIdle);
    Exit;
  end;

  if not Assigned(FTarget) then
  begin
    ScanForTarget;
    if not Assigned(FTarget) then
    begin
      if FZombieState <> zsIdle then SetState(zsIdle);
      Exit;
    end;
  end;

  if TModelActor(FTarget).IsDead then
  begin
    FTarget := nil;
    FIsInContactWithPlayer := False;
    FIsAttacking := False;
    SetState(zsIdle);
    Exit;
  end;

  if (FAttackTimer <= 0) and not FCanAttack then
  begin
    FCanAttack := True;
  end;

  Distance := GetDistanceToTarget;
  CanSee := CanSeeTarget;

  if CanSee then
  begin
    FLastKnownTargetPos := FTarget.GetPosition;
    FTargetLostTimer := 0.0;
  end
  else
  begin
    FTargetLostTimer := FTargetLostTimer + DeltaTime;
  end;

  // Логика атаки
  if FIsInContactWithPlayer then
  begin
    if FZombieState <> zsAttack then
      SetState(zsAttack);
    if FCanAttack and not FIsAttacking then
      PerformAttack;
  end
  else if CanSee and (Distance <= 0.9) then
  begin
    if FZombieState <> zsAttack then
      SetState(zsAttack);
    if FCanAttack and not FIsAttacking then
      PerformAttack;
  end
  else if CanSee and (Distance <= FDetectionRange) then
  begin
    if FZombieState <> zsChase then
      SetState(zsChase);
  end
  else if (FTargetLostTimer < 2.0) and (Vector3Distance(GetPosition, FLastKnownTargetPos) <= FDetectionRange) then
  begin
    if FZombieState <> zsChase then
      SetState(zsChase);
  end
  else
  begin
    if FZombieState <> zsIdle then
      SetState(zsIdle);
  end;

  case FZombieState of
    zsIdle: UpdateIdle(DeltaTime);
    zsChase: UpdateChase(DeltaTime);
    zsAttack: UpdateAttack(DeltaTime);
  end;
end;

procedure TZombieActor.UpdateChase(DeltaTime: single);
var
  DirToTarget: TVector3;
  TargetPos: TVector3;
begin
  if not FHitReactPlaying and not FDeathPlaying then
    SetAnimTreeState(1);

  if Assigned(FTarget) then
    TargetPos := FTarget.GetPosition
  else
    TargetPos := FLastKnownTargetPos;

  DirToTarget := Vector3Subtract(TargetPos, GetPosition);
  DirToTarget.y := 0;
  if Vector3Length(DirToTarget) > 0.1 then
  begin
    DirToTarget := Vector3Normalize(DirToTarget);
    FTargetYaw := ArcTan2(DirToTarget.x, DirToTarget.z);
  end;
end;

function TZombieActor.GetDistanceToTarget: single;
begin
  if Assigned(FTarget) then
    Result := Vector3Distance(GetPosition, FTarget.GetPosition)
  else
    Result := MaxSingle;
end;

procedure TZombieActor.ScanForTarget;
var
  i: integer;
  MActor: TModelActor;
  Dist: single;
begin
  if not Assigned(Engine) then Exit;
  if FIsDead then Exit;
  if FDeathPlaying then Exit;

  for i := 0 to Engine.Count - 1 do
  begin
    MActor := Engine[i];

    if Assigned(MActor) and (MActor <> Self) and (MActor.Name = 'Player') and not MActor.IsDead then
    begin
      Dist := Vector3Distance(GetPosition, MActor.GetPosition);
      if (Dist <= FDetectionRange) and (Dist > 0) then
      begin
        FTarget := MActor;
        FLastKnownTargetPos := MActor.GetPosition;
        Exit;
      end;
    end;
  end;
end;

function TZombieActor.CanSeeTarget: boolean;
var
  DirToTarget: TVector3;
  Distance: single;
  StartPos, EndPos: TVector3;
  HitShape: TKraftShape;
  HitTime: single;
  HitPoint, HitNormal: TKraftVector3;
  HitActor: TModelActor;
begin
  Result := False;
  if not Assigned(FTarget) or not Assigned(Engine) then Exit;
  if FIsDead then Exit;

  StartPos := GetPosition;
  EndPos := FTarget.GetPosition;
  DirToTarget := Vector3Subtract(EndPos, StartPos);
  Distance := Vector3Length(DirToTarget);

  if Distance > FDetectionRange then Exit;
  if Distance < 0.1 then Exit;

  DirToTarget := Vector3Normalize(DirToTarget);

  StartPos.y := StartPos.y + 0.8;
  EndPos.y := EndPos.y + 0.5;

  HitShape := nil;
  HitTime := 0;
  HitPoint := Vec3ToKraft(Vector3Zero);
  HitNormal := Vec3ToKraft(Vector3Up);

  if Engine.Physics.RayCast(
    Vec3ToKraft(StartPos),
    Vec3ToKraft(DirToTarget),
    Distance,
    HitShape,
    HitTime,
    HitPoint,
    HitNormal
  ) then
  begin
    if Assigned(HitShape) and Assigned(HitShape.UserData) then
    begin
      HitActor := TModelActor(HitShape.UserData);

      if HitActor = FTarget then
        Result := True
      else
      begin
        if (HitActor.Name = 'Map') or (HitActor.Name = 'Platform') then
          Result := False
        else
          Result := True;
      end;
    end;
  end
  else
  begin
    Result := True;
  end;
end;

procedure TZombieActor.SetTarget(ATarget: TModelActor);
begin
  FTarget := ATarget;
  if Assigned(FTarget) then
  begin
    FLastKnownTargetPos := FTarget.GetPosition;
    FTargetLostTimer := 0.0;
    if not FIsDead then
      SetState(zsChase);
  end
  else
    SetState(zsIdle);
end;

procedure TZombieActor.SetState(ANewState: TZombieState);
begin
  if FZombieState = ANewState then Exit;
  if FIsDead and (ANewState <> zsDead) then Exit;

  FZombieState := ANewState;
end;

procedure TZombieActor.TakeDamage(ADamage: single);
begin
  if FIsDead then Exit;
  if FDeathPlaying then Exit;

  FHealth := FHealth - ADamage;

  ApplyHitReact;

  if FHealth <= 0 then
  begin
    FHealth := 0;
    ApplyDeath;
  end;
end;

procedure TZombieActor.SetStats(AMaxHealth, AAttackDamage, AAttackRange, ADetectionRange, AChaseSpeed: single);
begin
  FMaxHealth := AMaxHealth;
  FHealth := AMaxHealth;
  FAttackDamage := AAttackDamage;
  FDetectionRange := ADetectionRange;
  FChaseSpeed := AChaseSpeed;
end;

procedure TZombieActor.ResetState;
begin
  FHealth := FMaxHealth;
  FIsDead := False;
  FDeathPlaying := False;
  FAttackTimer := 0;
  FAttackPauseTimer := 0;
  FCanAttack := True;
  FIsAttacking := False;
  FTarget := nil;
  FIsInContactWithPlayer := False;
  FTargetLostTimer := 0.0;
  FHitReactPlaying := False;
  SetState(zsIdle);

  if Assigned(Body) then
  begin
    Body.Flags := Body.Flags - [krbfIslandStatic];
    Body.GravityScale := 1.0;
  end;
end;

// ============================================================================
// КОЛЛИЗИИ
// ============================================================================
procedure TZombieActor.ZombieCollisionEnter(Sender, Other: TModelActor);
var
  Vel: TKraftVector3;
begin
  if (Other.Name = 'Map') or (Other.Name = 'Platform') then
  begin
    FGroundContactCount := FGroundContactCount + 1;
    FOnGround := True;
    FGroundNormal := Vector3Up;

    if Assigned(Body) then
    begin
      Vel := Body.LinearVelocity;
      if Vel.y < 0 then
      begin
        Vel.y := 0;
        Body.LinearVelocity := Vel;
      end;
    end;
  end;

  if (Other.Name = 'Player') and not FIsDead then
  begin
    FIsInContactWithPlayer := True;
    FTarget := Other;
    FLastKnownTargetPos := Other.GetPosition;
    FTargetLostTimer := 0.0;
    FAttackTimer := 0;
    FCanAttack := True;
  end;
end;

procedure TZombieActor.ZombieCollisionExit(Sender, Other: TModelActor);
begin
  if (Other.Name = 'Map') or (Other.Name = 'Platform') then
  begin
    if FGroundContactCount > 0 then
      FGroundContactCount := FGroundContactCount - 1;

    if FGroundContactCount = 0 then
    begin
      FOnGround := False;
      DoOnGroundChanged(False);
    end;
  end;

  if Other.Name = 'Player' then
  begin
    FIsInContactWithPlayer := False;
  end;
end;

procedure TZombieActor.ZombieCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);
begin
  if (Other.Name = 'Player') and not FIsDead then
  begin
    FIsInContactWithPlayer := True;
    FTarget := Other;
    FLastKnownTargetPos := Other.GetPosition;
    FTargetLostTimer := 0.0;
  end;



end;

end.
