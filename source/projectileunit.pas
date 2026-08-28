unit ProjectileUnit;

{$mode ObjFPC}{$H+}

interface

uses
  Raylib, SysUtils, ModelEngine, Kraft, KraftConvert, RayMath, Math,
  r3d, zombieUnit;

const
  PROJECTILE_LIFETIME = 2.0;
  PROJECTILE_SPEED = 30.0;
  PROJECTILE_DAMAGE = 25.0;

type
  { TProjectile }
  TProjectile = class(TDynamicModelActor)
  private
    FLifeTime: single;
    FMaxLifeTime: single;
    FSpeed: single;
    FDirection: TVector3;
    FDamage: single;
    FIsActive: boolean;
    FTrailLength: integer;
    FTrailPoints: array of TVector3;

    procedure UpdateTrail;
    procedure CheckCollision;
    procedure OnProjectileCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);
  public
    constructor Create(AParent: TModelEngine; AOrigin, ADirection: TVector3;
      ASpeed: single = PROJECTILE_SPEED; ADamage: single = PROJECTILE_DAMAGE);
    destructor Destroy; override;

    procedure Update(DeltaTime: single); override;
    procedure Draw; override;

    property IsActive: boolean read FIsActive;
  end;

implementation

constructor TProjectile.Create(AParent: TModelEngine; AOrigin, ADirection: TVector3;
  ASpeed: single; ADamage: single);
var
  SizeV: TVector3;
  i: integer;
begin
  SizeV := Vector3Create(0.05, 0.05, 0.05);

  inherited Create('', AParent, kstSphere, SizeV);

  FSpeed := ASpeed;
  FDamage := ADamage;
  FMaxLifeTime := PROJECTILE_LIFETIME;
  FLifeTime := 0.0;
  FIsActive := True;

  FDirection := Vector3Normalize(ADirection);

  Position := AOrigin;

  if Assigned(Body) then
  begin
    Body.SetRigidBodyType(krbtDYNAMIC);
    Body.GravityScale := 0.0;
    Body.LinearVelocityDamp := 0.0;

    Body.LinearVelocity := Vec3ToKraft(Vector3Scale(FDirection, FSpeed));

    Body.Flags := Body.Flags + [krbfLockRotationAxisX, krbfLockRotationAxisY, krbfLockRotationAxisZ];
  end;

  if Assigned(Shape) then
  begin
    Shape.Restitution := 0.0;
    Shape.Friction := 0.0;
    Shape.Density := 0.1;
  end;

  OnCollision := @OnProjectileCollision;

  Name := 'Bullet';
  Visible := True;
  Tint := YELLOW;

  FTrailLength := 10;
  SetLength(FTrailPoints, FTrailLength);
  for i := 0 to FTrailLength - 1 do
    FTrailPoints[i] := AOrigin;
end;

destructor TProjectile.Destroy;
begin
  FTrailPoints := nil;
  inherited Destroy;
end;

procedure TProjectile.UpdateTrail;
var
  i: integer;
begin
  if not FIsActive then Exit;

  for i := FTrailLength - 1 downto 1 do
    FTrailPoints[i] := FTrailPoints[i - 1];
  FTrailPoints[0] := GetPosition;
end;

procedure TProjectile.CheckCollision;
var
  i: integer;
  Actor: TModelActor;
  Zombie: TZombieActor;
begin
  if not FIsActive then Exit;

  for i := 0 to Engine.Count - 1 do
  begin
    Actor := Engine[i];
    if Assigned(Actor) and (Actor <> Self) then
    begin
      if Actor.IsCollidingWith(Self) then
      begin
        if Actor is TZombieActor then
        begin
          Zombie := TZombieActor(Actor);
          Zombie.TakeDamage(FDamage);
        end;

        // Просто Dead - Engine сам перестанет обновлять и рисовать
        Dead;
        FIsActive := False;
        Exit;
      end;
    end;
  end;
end;

procedure TProjectile.OnProjectileCollision(Sender, Other: TModelActor; const ContactPoint, Normal: TVector3);
var
  Zombie: TZombieActor;
begin
  if not FIsActive then Exit;

  if Other is TZombieActor then
  begin
    Zombie := TZombieActor(Other);
    Zombie.TakeDamage(FDamage);
  end;

  Dead;
  FIsActive := False;
end;

procedure TProjectile.Update(DeltaTime: single);
begin
  if not FIsActive then Exit;
  if IsDead then Exit;

  inherited Update(DeltaTime);

  FLifeTime := FLifeTime + DeltaTime;

  if FLifeTime >= FMaxLifeTime then
  begin
    Dead;
    FIsActive := False;
    Exit;
  end;

  CheckCollision;
  UpdateTrail;
end;

procedure TProjectile.Draw;
var
  i: integer;
  Pos: TVector3;
  Alpha: single;
  Color: TColor;
begin
  if not Visible or IsDead or not FIsActive then Exit;

  // Рисуем трейл
  for i := 0 to FTrailLength - 2 do
  begin
    if Vector3Distance(FTrailPoints[i], FTrailPoints[i + 1]) > 0.01 then
    begin
      Alpha := 1.0 - (i / FTrailLength);
      Color := ColorAlpha(YELLOW, Alpha * 0.5);
      DrawLine3D(FTrailPoints[i], FTrailPoints[i + 1], Color);
    end;
  end;

  // Рисуем пулю
  Pos := GetPosition;
  DrawSphere(Pos, 0.03, YELLOW);
  DrawSphere(Pos, 0.06, ColorAlpha(YELLOW, 0.3));
end;

end.
