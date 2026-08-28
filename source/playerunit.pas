unit PlayerUnit;

{$mode ObjFPC}{$H+}

interface

uses
  Raylib, SysUtils, Contnrs, ModelEngine, Kraft, KraftConvert, RayMath, Math,
  r3d, rlTPCamera, rlFPCamera, cameraUnit, ProjectileUnit, ZombieUnit;

const

  PLAYER_SPEED = 2.5;
  PLAYER_RUN_SPEED = 6.0;
  PLAYER_JUMP_FORCE = 2.0;
  GROUND_RAY_LENGTH = 0.8;
  SHOOT_COOLDOWN = 0.3;

  Vector3Up: TVector3 = (x: 0.0; y: 1.0; z: 0.0);

type
  TAnimState = (
    asIdle,
    asWalk,
    asRun,
    asJump,
    asDead,
    asHitReact
  );

  PMatrixArray = ^TMatrixArray;
  TMatrixArray = array[0..MaxInt div SizeOf(TMatrix)-1] of TMatrix;

  { TPlayerActor }
  TPlayerActor = class(TActionActor)
  private
    FAnimTree: TR3D_AnimationTree;
    FSwitchNode: PR3D_AnimationTreeNode;
    FSwitchParams: TR3D_SwitchNodeParams;
    FIdleNode, FWalkNode, FRunNode, FJumpNode, FHitReactNode, FDeathNode: PR3D_AnimationTreeNode;

    FOriginalTint: TColor;
    FInputForward: boolean;
    FInputBackward: boolean;
    FInputLeft: boolean;
    FInputRight: boolean;
    FInputJump: boolean;
    FInputShoot: boolean;
    FPrevJumpPressed: boolean;
    FIsMoving: boolean;
    FAnimState: TAnimState;
    FAnimInitialized: boolean;
    FJumpAnimPlaying: boolean;
    FJumpAnimStarted: boolean;
    FJumpAnimTime: single;
    FIsJumpingInternal: boolean;
    FRayHit: boolean;
    FRayHitPoint: TVector3;
    FRayHitNormal: TVector3;

    FHitReactPlaying: boolean;
    FHitReactTime: single;
    FHitReactDuration: single;

    FDeathPlaying: boolean;
    FDeathTime: single;
    FDeathDuration: single;

    FShootCooldown: single;
    FShootTimer: single;

    FIdleAnimName: string;
    FWalkAnimName: string;
    FRunAnimName: string;
    FJumpAnimName: string;
    FHitReactAnimName: string;
    FDeathAnimName: string;

    // === ОРУЖИЕ ===
    FWeaponModel: TR3D_Model;
    FWeaponBoneName: string;
    FWeaponOffset: TVector3;
    FWeaponRotationOffset: TVector3;

    procedure InitAnimationTree;
    procedure SetAnimTreeState(AStateIndex: integer);
    procedure PerformShoot;

  protected
    procedure DoBeforeUpdate(DeltaTime: single); override;
    procedure DoAfterUpdate(DeltaTime: single); override;
    procedure DoOnGroundChanged(NewOnGround: boolean); override;
    function GetMoveDirection(DeltaTime: single): TVector3; override;
    function IsJumpKeyPressed: boolean; override;
    procedure UpdateAnimation(DeltaTime: single); override;

  public
    constructor Create(AModelPath: string; AParent: TModelEngine; ASize: TVector3);
    destructor Destroy; override;

    procedure PrintSkeletonBones;
    procedure CheckOcclusion;
    procedure SetOcclusionEnabled(Enabled: boolean);
    procedure SetInputState(AForward, ABackward, ALeft, ARight, AJump, AShoot: boolean);
    procedure SetAnimationNames(const AIdle, AWalk, ARun, AJump, AHitReact, ADeath: string);

    procedure PlayerCollisionEnter(Sender, Other: TModelActor);
    procedure PlayerCollisionExit(Sender, Other: TModelActor);
    procedure PlayerCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);

    procedure SetAnimState(AnimState: TAnimState);
    function IsJumpJustPressed: boolean;
    procedure ForceJumpAnimation;
    procedure UpdateJumpAnimation(DeltaTime: single);
    procedure UpdateAnimations;
    function CheckGroundWithRay: boolean;

    procedure ApplyHitReact;
    procedure PlayHitReact;
    procedure UpdateHitReact(DeltaTime: single);

    procedure ApplyDeath;
    procedure PlayDeath;
    procedure UpdateDeath(DeltaTime: single);

    // === ОРУЖИЕ ===
    procedure InitWeapon(const AModelPath, ABoneName: string; const AOffset, ARotOffset: TVector3);
    function GetWeaponWorldTransform: TMatrix;
    procedure DrawWeapon;
    procedure Draw; override;

    property RayHit: boolean read FRayHit;
    property RayHitPoint: TVector3 read FRayHitPoint;
    property RayHitNormal: TVector3 read FRayHitNormal;
    property IsJumping: boolean read FIsJumpingInternal;
  end;

implementation

constructor TPlayerActor.Create(AModelPath: string; AParent: TModelEngine; ASize: TVector3);
begin
  inherited Create(AModelPath, AParent, ASize, PLAYER_SPEED, PLAYER_JUMP_FORCE);

  FOriginalTint := WHITE;
  FInputForward := False;
  FInputBackward := False;
  FInputLeft := False;
  FInputRight := False;
  FInputJump := False;
  FInputShoot := False;
  FPrevJumpPressed := False;
  FIsMoving := False;
  FAnimInitialized := False;
  FAnimState := asIdle;
  FJumpAnimPlaying := False;
  FJumpAnimStarted := False;
  FJumpAnimTime := 0.0;
  FIsJumpingInternal := False;
  FRayHit := False;
  FRayHitPoint := Vector3Zero;
  FRayHitNormal := Vector3Up;

  FHitReactPlaying := False;
  FHitReactTime := 0.0;
  FHitReactDuration := 0.3;

  FDeathPlaying := False;
  FDeathTime := 0.0;
  FDeathDuration := 2.0;

  FShootCooldown := SHOOT_COOLDOWN;
  FShootTimer := 0.0;

  FIdleAnimName := 'Idle_Gun';
  FWalkAnimName := 'Walk_Gun';
  FRunAnimName := 'Run_Gun';
  FJumpAnimName := 'Jump_Idle';
  FHitReactAnimName := 'HitReact';
  FDeathAnimName := 'Death';

  Self.CamLayer := R3D_LAYER_02;

  OnCollisionEnter := @PlayerCollisionEnter;
  OnCollisionExit := @PlayerCollisionExit;
  OnCollision := @PlayerCollision;

  FWeaponModel.meshCount := 0;
  FWeaponModel.meshes := nil;
  FWeaponBoneName := '';
  FWeaponOffset := Vector3Zero;
  FWeaponRotationOffset := Vector3Zero;

  InitAnimationTree;
  FAnimInitialized := True;
end;

destructor TPlayerActor.Destroy;
begin
  if FWeaponModel.meshCount > 0 then
    R3D_UnloadModel(FWeaponModel, True);

  if FSwitchNode <> nil then
    R3D_UnloadAnimationTree(FAnimTree);

  inherited Destroy;
end;

procedure TPlayerActor.PrintSkeletonBones;
var
  i: Integer;
  BoneInfo: PR3D_BoneInfo;
  BoneName: string;
begin
  if not FModelLoaded then
  begin
   // WriteLn('[PLAYER DEBUG] Model not loaded.');
    Exit;
  end;

  if (FModel.skeleton.boneCount = 0) or not Assigned(FModel.skeleton.bones) then
  begin
    //WriteLn('[PLAYER DEBUG] Model has no skeleton.');
    Exit;
  end;

 // WriteLn('=========================================================');
 // WriteLn('[PLAYER DEBUG] SKELETON BONE LIST (Total: ', FModel.skeleton.boneCount, ')');
 // WriteLn('=========================================================');

  for i := 0 to FModel.skeleton.boneCount - 1 do
  begin
    BoneInfo := @FModel.skeleton.bones[i];
    BoneName := string(BoneInfo^.name);
   // WriteLn(Format('Index: %3d | Name: %-35s | Parent: %2d', [i, BoneName, BoneInfo^.parent]));
  end;

  //WriteLn('=========================================================');
end;

procedure TPlayerActor.InitAnimationTree;
var
  AnimParams: TR3D_AnimationNodeParams;
  AnimState: TR3D_AnimationState;
begin
  if not AnimationsLoaded then
  begin
   // WriteLn('[PLAYER] ERROR: Animations not loaded!');
    Exit;
  end;

 // WriteLn('[PLAYER] Initializing animation tree...');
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

  StrPCopy(AnimParams.name, FIdleAnimName);
  FIdleNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  StrPCopy(AnimParams.name, FWalkAnimName);
  FWalkNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  StrPCopy(AnimParams.name, FRunAnimName);
  FRunNode := R3D_CreateAnimationNode(@FAnimTree, AnimParams);

  AnimState.loop := False;
  AnimState.play := True;
  AnimState.speed := 1.0;
  AnimParams.state := AnimState;
  AnimParams.looper := False;
  StrPCopy(AnimParams.name, FJumpAnimName);
  FJumpNode := R3D_CreateAnimationNodeEx(@FAnimTree, AnimParams, False);

  AnimState.loop := False;
  AnimState.play := True;
  AnimState.speed := 1.0;
  AnimParams.state := AnimState;
  AnimParams.looper := False;
  StrPCopy(AnimParams.name, FHitReactAnimName);
  FHitReactNode := R3D_CreateAnimationNodeEx(@FAnimTree, AnimParams, False);

  AnimState.loop := False;
  AnimState.play := True;
  AnimState.speed := 1.0;
  AnimParams.state := AnimState;
  AnimParams.looper := False;
  StrPCopy(AnimParams.name, FDeathAnimName);
  FDeathNode := R3D_CreateAnimationNodeEx(@FAnimTree, AnimParams, False);

  FSwitchParams.synced := False;
  FSwitchParams.activeInput := 0;
  FSwitchParams.xFadeTime := 0.15;

  FSwitchNode := R3D_CreateSwitchNode(@FAnimTree, 6, FSwitchParams);

  if FSwitchNode <> nil then
  begin
    if FIdleNode <> nil then R3D_AddAnimationNode(FSwitchNode, FIdleNode, 0);
    if FWalkNode <> nil then R3D_AddAnimationNode(FSwitchNode, FWalkNode, 1);
    if FRunNode <> nil then R3D_AddAnimationNode(FSwitchNode, FRunNode, 2);
    if FJumpNode <> nil then R3D_AddAnimationNode(FSwitchNode, FJumpNode, 3);
    if FHitReactNode <> nil then R3D_AddAnimationNode(FSwitchNode, FHitReactNode, 4);
    if FDeathNode <> nil then R3D_AddAnimationNode(FSwitchNode, FDeathNode, 5);

    R3D_AddRootAnimationNode(@FAnimTree, FSwitchNode);
    //WriteLn('[PLAYER] Animation tree initialized successfully');
  end;
end;

procedure TPlayerActor.SetAnimTreeState(AStateIndex: integer);
begin
  if FSwitchNode = nil then Exit;
  if FSwitchParams.activeInput = AStateIndex then Exit;

  FSwitchParams.activeInput := AStateIndex;
  R3D_SetSwitchNodeParams(FSwitchNode, FSwitchParams);
end;

procedure TPlayerActor.UpdateAnimation(DeltaTime: single);
begin
  // Пустая - дерево анимаций обновляется в DoAfterUpdate
end;

procedure TPlayerActor.DoBeforeUpdate(DeltaTime: single);
var
  ForwardDir: TVector3;
  CamAngles: TVector2;
begin
  if FDeathPlaying then Exit;

  if CurrentCameraMode = 0 then
    CamAngles := TP_Camera.ViewAngles
  else
    CamAngles := FP_Camera.ViewAngles;

  ForwardDir := GetForwardFromAngles(CamAngles.x, CamAngles.y);
  ForwardDir.y := 0;
  if Vector3Length(ForwardDir) > 0 then
    ForwardDir := Vector3Normalize(ForwardDir)
  else
    ForwardDir := Vector3Create(0, 0, 1);

  FTargetYaw := ArcTan2(ForwardDir.x, ForwardDir.z);

  if FShootTimer > 0 then
    FShootTimer := FShootTimer - DeltaTime;

  if FInputShoot and (FShootTimer <= 0) and not FDeathPlaying then
  begin
    PerformShoot;
    FShootTimer := FShootCooldown;
  end;
end;

procedure TPlayerActor.DoAfterUpdate(DeltaTime: single);
begin
  if FSwitchNode <> nil then
    R3D_UpdateAnimationTree(@FAnimTree, DeltaTime);

  CheckGroundWithRay;
  CheckOcclusion;

  UpdateDeath(DeltaTime);
  if not FDeathPlaying then
  begin
    UpdateJumpAnimation(DeltaTime);
    UpdateHitReact(DeltaTime);
    UpdateAnimations;
  end;
end;

procedure TPlayerActor.DoOnGroundChanged(NewOnGround: boolean);
begin
  if NewOnGround then
  begin
    FJumpAnimPlaying := False;
    FJumpAnimStarted := False;
    FIsJumpingInternal := False;
    if FAnimState = asJump then
      FAnimState := asIdle;
  end;
end;

function TPlayerActor.GetMoveDirection(DeltaTime: single): TVector3;
var
  ForwardDir, RightDir: TVector3;
  TargetMoveDir: TVector3;
begin
  if FDeathPlaying then
  begin
    Result := Vector3Zero;
    FIsMoving := False;
    Exit;
  end;

  ForwardDir := GetForwardDirection;
  RightDir := GetRightDirection;

  TargetMoveDir := Vector3Zero;
  FIsMoving := False;

  if FInputForward then
  begin
    TargetMoveDir := Vector3Add(TargetMoveDir, ForwardDir);
    FIsMoving := True;
  end;
  if FInputBackward then
  begin
    TargetMoveDir := Vector3Subtract(TargetMoveDir, ForwardDir);
    FIsMoving := True;
  end;
  if FInputLeft then
  begin
    TargetMoveDir := Vector3Subtract(TargetMoveDir, RightDir);
    FIsMoving := True;
  end;
  if FInputRight then
  begin
    TargetMoveDir := Vector3Add(TargetMoveDir, RightDir);
    FIsMoving := True;
  end;

  Result := TargetMoveDir;
end;

function TPlayerActor.IsJumpKeyPressed: boolean;
begin
  Result := FInputJump and not FDeathPlaying;
end;

function TPlayerActor.IsJumpJustPressed: boolean;
begin
  Result := FInputJump and not FPrevJumpPressed and not FDeathPlaying;
end;

procedure TPlayerActor.ForceJumpAnimation;
begin
  if not FJumpAnimStarted and AnimationsLoaded and not FDeathPlaying then
  begin
    FJumpAnimStarted := True;
    FJumpAnimPlaying := True;
    FJumpAnimTime := 0.0;
    FIsJumpingInternal := True;
    SetAnimTreeState(3);
  end;
end;

procedure TPlayerActor.UpdateJumpAnimation(DeltaTime: single);
begin
  if FJumpAnimPlaying and AnimationsLoaded then
  begin
    FJumpAnimTime := FJumpAnimTime + DeltaTime;

    if FJumpAnimTime > 0.5 then
    begin
      if OnGround then
      begin
        FJumpAnimPlaying := False;
        FIsJumpingInternal := False;
        FAnimState := asIdle;
      end;
    end;
  end;
end;

procedure TPlayerActor.ApplyHitReact;
begin
  if FHitReactPlaying then Exit;
  if FDeathPlaying then Exit;
  if IsDead then Exit;
  PlayHitReact;
end;

procedure TPlayerActor.PlayHitReact;
var
  Params: TR3D_AnimationNodeParams;
begin
  if FHitReactPlaying then Exit;
  if FDeathPlaying then Exit;
  if IsDead then Exit;

  FHitReactPlaying := True;
  FHitReactTime := 0.0;
  FAnimState := asHitReact;

  SetAnimTreeState(4);

  if FHitReactNode <> nil then
  begin
    Params := R3D_GetAnimationNodeParams(FHitReactNode);
    Params.state.currentTime := 0.0;
    Params.state.play := True;
    Params.state.speed := 1.0;
    R3D_SetAnimationNodeParams(FHitReactNode, Params);
  end;
end;

procedure TPlayerActor.UpdateHitReact(DeltaTime: single);
begin
  if not FHitReactPlaying then Exit;

  FHitReactTime := FHitReactTime + DeltaTime;

  if FHitReactTime >= FHitReactDuration then
  begin
    FHitReactPlaying := False;
    if FIsMoving then
      FAnimState := asWalk
    else
      FAnimState := asIdle;
  end;
end;

procedure TPlayerActor.ApplyDeath;
begin
  if FDeathPlaying then Exit;
  if IsDead then Exit;
  PlayDeath;
end;

procedure TPlayerActor.PlayDeath;
var
  Params: TR3D_AnimationNodeParams;
begin
  if FDeathPlaying then Exit;

  FDeathPlaying := True;
  FDeathTime := 0.0;

  SetAnimTreeState(5);

  if FDeathNode <> nil then
  begin
    Params := R3D_GetAnimationNodeParams(FDeathNode);
    Params.state.currentTime := 0.0;
    Params.state.play := True;
    Params.state.speed := 1.0;
    R3D_SetAnimationNodeParams(FDeathNode, Params);
  end;

  if Assigned(Body) then
  begin
    Body.LinearVelocity := Vec3ToKraft(Vector3Zero);
    Body.GravityScale := 0;
  end;
end;

procedure TPlayerActor.UpdateDeath(DeltaTime: single);
begin
  if not FDeathPlaying then Exit;
  FDeathTime := FDeathTime + DeltaTime;
end;

procedure TPlayerActor.PerformShoot;
var
  StartPos, Dir: TVector3;
  CamAngles: TVector2;
  Projectile: TProjectile;
begin
  if IsDead then Exit;
  if FDeathPlaying then Exit;

  if CurrentCameraMode = 0 then
    CamAngles := TP_Camera.ViewAngles
  else
    CamAngles := FP_Camera.ViewAngles;

  StartPos := GetPosition;
  StartPos.y := StartPos.y + 0.8;
  Dir := GetForwardFromAngles(CamAngles.x, CamAngles.y);

  Projectile := TProjectile.Create(Engine, StartPos, Dir);
end;

function TPlayerActor.CheckGroundWithRay: boolean;
var
  Pos, Dir: TVector3;
  HitPoint, HitNormal: TKraftVector3;
  HitTime: single;
  HitShape: TKraftShape;
  HitActor: TModelActor;
begin
  Result := False;
  FRayHit := False;

  if not Assigned(Engine) then Exit;

  Pos := GetPosition;
  Dir := Vector3Create(0, -1, 0);

  HitShape := nil;
  HitTime := 0;
  HitPoint := Vec3ToKraft(Vector3Zero);
  HitNormal := Vec3ToKraft(Vector3Up);

  if Engine.Physics.RayCast(Vec3ToKraft(Pos), Vec3ToKraft(Dir), GROUND_RAY_LENGTH,
                            HitShape, HitTime, HitPoint, HitNormal) then
  begin
    if Assigned(HitShape) and Assigned(HitShape.UserData) then
    begin
      if TObject(HitShape.UserData) is TModelActor then
      begin
        HitActor := TModelActor(HitShape.UserData);
        if (HitActor.Name = 'Map') or (HitActor.Name = 'Platform') then
        begin
          Result := True;
          FRayHit := True;
          FRayHitPoint := KraftToVec3(HitPoint);
          FRayHitNormal := KraftToVec3(HitNormal);
        end;
      end;
    end;
  end;
end;

procedure TPlayerActor.UpdateAnimations;
var
  StateIndex: integer;
begin
  if (not AnimationsLoaded) or (not FAnimInitialized) then Exit;

  if FDeathPlaying then Exit;
  if FHitReactPlaying then Exit;
  if FJumpAnimPlaying then Exit;

  if (FAnimState in [asWalk, asRun]) and not FIsMoving then
    FAnimState := asIdle;

  case FAnimState of
    asIdle:     StateIndex := 0;
    asWalk:     StateIndex := 1;
    asRun:      StateIndex := 2;
    asJump:     StateIndex := 3;
    asHitReact: StateIndex := 4;
    asDead:     StateIndex := 5;
    else        StateIndex := 0;
  end;

  SetAnimTreeState(StateIndex);
end;

procedure TPlayerActor.SetInputState(AForward, ABackward, ALeft, ARight, AJump, AShoot: boolean);
begin
  FPrevJumpPressed := FInputJump;
  FInputForward := AForward;
  FInputBackward := ABackward;
  FInputLeft := ALeft;
  FInputRight := ARight;
  FInputJump := AJump;
  FInputShoot := AShoot;
end;

procedure TPlayerActor.SetAnimationNames(const AIdle, AWalk, ARun, AJump, AHitReact, ADeath: string);
begin
  FIdleAnimName := AIdle;
  FWalkAnimName := AWalk;
  FRunAnimName := ARun;
  FJumpAnimName := AJump;
  FHitReactAnimName := AHitReact;
  FDeathAnimName := ADeath;
end;

procedure TPlayerActor.SetAnimState(AnimState: TAnimState);
begin
  if FDeathPlaying then
  begin
    if AnimState = asDead then FAnimState := AnimState;
    Exit;
  end;

  if (AnimState = asJump) then
  begin
    if FJumpAnimPlaying then
    begin
      FAnimState := AnimState;
      Exit;
    end;
    if OnGround and IsJumpJustPressed then
    begin
      FAnimState := AnimState;
      ForceJumpAnimation;
      Exit;
    end;
    Exit;
  end
  else if AnimState = asHitReact then
  begin
    PlayHitReact;
    Exit;
  end
  else if AnimState = asDead then
  begin
    PlayDeath;
    Exit;
  end
  else
    FAnimState := AnimState;
end;

procedure TPlayerActor.PlayerCollisionEnter(Sender, Other: TModelActor);
var
  Vel: TKraftVector3;
begin
  if (Other.Name = 'Map') or (Other.Name = 'Platform') then
  begin
    FGroundContactCount := FGroundContactCount + 1;
    FOnGround := True;
    FIsJumping := False;
    FIsJumpingInternal := False;
    FGroundNormal := Vector3Up;
    FJumpAnimPlaying := False;
    FJumpAnimStarted := False;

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
end;

procedure TPlayerActor.PlayerCollisionExit(Sender, Other: TModelActor);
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
end;

procedure TPlayerActor.PlayerCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);
begin
  if (Other.Name = 'Map') or (Other.Name = 'Platform') then
    FGroundNormal := Normal;
end;

procedure TPlayerActor.CheckOcclusion;
var
  IsOccluded: boolean;
  TargetPos: TVector3;
begin
  if not TPCameraGetOcclusionEnabled then
  begin
    Tint := FOriginalTint;
    Exit;
  end;

  TargetPos := GetPosition + Vector3Create(0, 0.5, 0);

  if CurrentCameraMode = 0 then
    IsOccluded := TPCameraCheckOcclusionWithPhysics(TP_Camera, TargetPos, Engine.Physics, Self, [0])
  else
    IsOccluded := False;

  if IsOccluded then
    Tint := ColorAlpha(FOriginalTint, 0.3)
  else
    Tint := FOriginalTint;
end;

procedure TPlayerActor.SetOcclusionEnabled(Enabled: boolean);
begin
  TPCameraSetOcclusionEnabled(Enabled);
end;

// ============================================================================
// ОРУЖИЕ — ТОЧНЫЙ ПЕРЕВОД КОДА АВТОРА R3D
// ============================================================================

procedure TPlayerActor.InitWeapon(const AModelPath, ABoneName: string; const AOffset, ARotOffset: TVector3);
begin
  if FWeaponModel.meshCount > 0 then
    R3D_UnloadModel(FWeaponModel, True);

  FWeaponModel := R3D_LoadModel(PAnsiChar(AnsiString(AModelPath)));

  if FWeaponModel.meshCount = 0 then
  begin
    //WriteLn('[PLAYER] ERROR: Failed to load weapon model: ' + AModelPath);
    Exit;
  end;

  FWeaponBoneName := ABoneName;
  FWeaponOffset := AOffset;
  FWeaponRotationOffset := ARotOffset;

  //WriteLn('[PLAYER] Weapon loaded successfully on bone: ' + ABoneName);
end;

function TPlayerActor.GetWeaponWorldTransform: TMatrix;
var
  BoneIndex: Integer;
  BoneMatrix: TMatrix;
  ModelMatrix: TMatrix;
  OffsetMatrix: TMatrix;
begin
  Result := MatrixIdentity();

  if (FWeaponModel.meshCount = 0) or (FWeaponBoneName = '') then Exit;
  if not R3D_IsAnimationPlayerValid(FAnimTree.player) then Exit;

  BoneIndex := R3D_GetSkeletonBoneIndex(FAnimTree.player.skeleton, PAnsiChar(AnsiString(FWeaponBoneName)));
  if BoneIndex < 0 then Exit;

  // Берём modelPose кости
  BoneMatrix := PMatrixArray(FAnimTree.player.modelPose)^[BoneIndex];

  // Умножаем на мировую матрицу модели
  ModelMatrix := Self.ModelTransform;
  BoneMatrix := MatrixMultiply(BoneMatrix, ModelMatrix);

  // ВАЖНО: Сначала сдвиг, ПОТОМ вращение (в локальном пространстве оружия)
  OffsetMatrix := MatrixIdentity();
  OffsetMatrix := MatrixMultiply(OffsetMatrix, MatrixTranslate(FWeaponOffset.x, FWeaponOffset.y, FWeaponOffset.z));
  OffsetMatrix := MatrixMultiply(OffsetMatrix, MatrixRotateX(FWeaponRotationOffset.x * DEG2RAD));
  OffsetMatrix := MatrixMultiply(OffsetMatrix, MatrixRotateY(FWeaponRotationOffset.y * DEG2RAD));
  OffsetMatrix := MatrixMultiply(OffsetMatrix, MatrixRotateZ(FWeaponRotationOffset.z * DEG2RAD));

  // КРИТИЧЕСКИ ВАЖНО: умножаем OffsetMatrix ПЕРЕД BoneMatrix!
  // Это значит: сначала применяем локальное смещение/поворот оружия,
  // а потом уже преобразуем в мировые координаты через кость.
  Result := MatrixMultiply(OffsetMatrix, BoneMatrix);
end;

procedure TPlayerActor.DrawWeapon;
var
  WeaponTransform: TMatrix;
begin
  if FWeaponModel.meshCount = 0 then Exit;

  WeaponTransform := GetWeaponWorldTransform;
  R3D_DrawModelPro(FWeaponModel, WeaponTransform);
end;

procedure TPlayerActor.Draw;
begin
  inherited Draw;
  DrawWeapon;
end;

end.
