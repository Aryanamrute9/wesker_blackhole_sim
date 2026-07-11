// BlackHoleActor.cpp
#include "BlackHoleActor.h"
#include "Kismet/GameplayStatics.h"
#include "Kismet/KismetMaterialLibrary.h"
#include "Engine/World.h"

ABlackHoleActor::ABlackHoleActor()
{
    PrimaryActorTick.bCanEverTick = true;
    PrimaryActorTick.TickInterval = 0.033f; // ~30fps tick is enough for slider updates
}

void ABlackHoleActor::BeginPlay()
{
    Super::BeginPlay();
    PushAllParametersToMPC();
}

void ABlackHoleActor::OnConstruction(const FTransform& Transform)
{
    Super::OnConstruction(Transform);
    // This fires every time you drag a slider in the Details panel in-editor.
    PushAllParametersToMPC();
}

void ABlackHoleActor::Tick(float DeltaTime)
{
    Super::Tick(DeltaTime);
    // This fires every frame during play, keeping values live.
    PushAllParametersToMPC();
}

void ABlackHoleActor::PushAllParametersToMPC()
{
    if (!BlackHoleMPC)
    {
        BlackHoleMPC = Cast<UMaterialParameterCollection>(StaticLoadObject(UMaterialParameterCollection::StaticClass(), nullptr, TEXT("/Game/MPC_Blackhole.MPC_Blackhole")));
    }

    if (!BlackHoleMPC || !GetWorld())
    {
        return;
    }

    UWorld* World = GetWorld();

    // Push all scalar parameters
    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("BlackHoleMass"), Mass);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("SizeScale"), SizeScale);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("Spin"), Spin);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("DustIntensity"), DustIntensity);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("DiskBrightness"), DiskBrightness);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("Saturation"), Saturation);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("Contrast"), Contrast);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("TintAmount"), TintAmount);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("SuperSampleCount"), static_cast<float>(SuperSampleCount));

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("DopplerSuppression"), DopplerSuppression);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("Exposure"), Exposure);

    UKismetMaterialLibrary::SetScalarParameterValue(World, BlackHoleMPC,
        FName("DebugStepCount"), static_cast<float>(DebugStepCount));

    // Push all vector/color parameters
    UKismetMaterialLibrary::SetVectorParameterValue(World, BlackHoleMPC,
        FName("BlackHolePosition"), FLinearColor(GetActorLocation()));

    UKismetMaterialLibrary::SetVectorParameterValue(World, BlackHoleMPC,
        FName("DustColor"), DustColor);

    UKismetMaterialLibrary::SetVectorParameterValue(World, BlackHoleMPC,
        FName("TintColor"), TintColor);
}

void ABlackHoleActor::SetSchwarzschild()
{
    Spin = 0.0f;
    PushAllParametersToMPC();
}

void ABlackHoleActor::SetExtremeCoRotating()
{
    Spin = 0.995f;
    PushAllParametersToMPC();
}

void ABlackHoleActor::SetExtremeContraRotating()
{
    Spin = -0.995f;
    PushAllParametersToMPC();
}

void ABlackHoleActor::SetModerateCoRotating()
{
    Spin = 0.50f;
    PushAllParametersToMPC();
}

void ABlackHoleActor::SetModerateContraRotating()
{
    Spin = -0.50f;
    PushAllParametersToMPC();
}


