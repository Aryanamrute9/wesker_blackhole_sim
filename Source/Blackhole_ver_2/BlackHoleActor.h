// BlackHoleActor.h
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "Materials/MaterialParameterCollection.h"
#include "BlackHoleActor.generated.h"

UCLASS()
class BLACKHOLE_VER_2_API ABlackHoleActor : public AActor
{
    GENERATED_BODY()

public:
    ABlackHoleActor();

protected:
    virtual void BeginPlay() override;
    virtual void OnConstruction(const FTransform& Transform) override;

public:
    virtual void Tick(float DeltaTime) override;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Core",
        meta = (ClampMin = "0.5", ClampMax = "2.0", UIMin = "0.5", UIMax = "2.0"))
    float Mass = 1.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Core",
        meta = (ClampMin = "0.01", ClampMax = "10.0", UIMin = "0.1", UIMax = "5.0"))
    float SizeScale = 1.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Core",
        meta = (ClampMin = "-0.999", ClampMax = "0.999", UIMin = "-0.999", UIMax = "0.999"))
    float Spin = 0.998f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Disk",
        meta = (ClampMin = "0.0", ClampMax = "0.5", UIMin = "0.0", UIMax = "0.5"))
    float DustIntensity = 0.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Disk",
        meta = (ClampMin = "0.1", ClampMax = "5.0", UIMin = "0.1", UIMax = "5.0"))
    float DiskBrightness = 1.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Disk")
    FLinearColor DustColor = FLinearColor(0.95f, 0.88f, 0.72f, 1.0f);

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Color Grade",
        meta = (ClampMin = "0.0", ClampMax = "2.0", UIMin = "0.0", UIMax = "2.0"))
    float Saturation = 1.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Color Grade",
        meta = (ClampMin = "0.5", ClampMax = "3.0", UIMin = "0.5", UIMax = "3.0"))
    float Contrast = 1.2f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Color Grade")
    FLinearColor TintColor = FLinearColor(1.0f, 0.92f, 0.84f, 1.0f);

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Color Grade",
        meta = (ClampMin = "0.0", ClampMax = "1.0", UIMin = "0.0", UIMax = "1.0"))
    float TintAmount = 0.3f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Rendering",
        meta = (ClampMin = "1", ClampMax = "4", UIMin = "1", UIMax = "4"))
    int32 SuperSampleCount = 4;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Rendering",
        meta = (ClampMin = "0.0", ClampMax = "1.0", UIMin = "0.0", UIMax = "1.0"))
    float DopplerSuppression = 0.5f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Rendering",
        meta = (ClampMin = "0.05", ClampMax = "5.0", UIMin = "0.05", UIMax = "5.0"))
    float Exposure = 1.0f;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Setup",
        meta = (ClampMin = "0", ClampMax = "1", UIMin = "0", UIMax = "1"))
    int32 DebugStepCount = 0;

    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Black Hole | Setup")
    UMaterialParameterCollection* BlackHoleMPC = nullptr;

    // === PRESETS ===
    UFUNCTION(CallInEditor, Category = "Black Hole | Presets")
    void SetSchwarzschild();

    UFUNCTION(CallInEditor, Category = "Black Hole | Presets")
    void SetExtremeCoRotating();

    UFUNCTION(CallInEditor, Category = "Black Hole | Presets")
    void SetExtremeContraRotating();

    UFUNCTION(CallInEditor, Category = "Black Hole | Presets")
    void SetModerateCoRotating();

    UFUNCTION(CallInEditor, Category = "Black Hole | Presets")
    void SetModerateContraRotating();

private:
    void PushAllParametersToMPC();
};
