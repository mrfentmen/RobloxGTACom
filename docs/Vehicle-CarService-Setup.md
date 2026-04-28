# Vehicle CarService Setup

This guide documents the tag-driven vehicle runtime introduced in CarService.

## Runtime Architecture

Server:
- Script: src/server/CarService.luau
- Init hook: src/server/init.server.luau (CarService.Init())

Discovery:
- CollectionService tag: car
- Every tagged Model is registered on startup and on tag-added.
- Tag-removed or destroyed models are cleaned up automatically.

## Required Model Structure

Each tagged car model must include:
- Configurations (Folder-like container with NumberValues)
- Chassis (BasePart)
- DriveSeat (VehicleSeat or Seat)

Expected optional parts:
- Thruster parts named Thruster (for wheel animation/raycast suspension visuals)
- WheelWeld under each Thruster (Weld or Motor6D)
- EngineBlock.Running (Sound)
- LocalCarScript (LocalScript) if using legacy client controller

If BodyPosition or BodyGyro is missing under Chassis, CarService auto-creates them.

## Drive Modes

Mode 1: Legacy local controller
- Used when LocalCarScript exists in car model.
- Script is cloned into occupant PlayerGui and gets Car ObjectValue.
- Chassis network ownership is assigned to occupant.

Mode 2: Server fallback controller
- Used when LocalCarScript is missing.
- Server applies seat-based throttle/steer directly to chassis velocity.
- Chassis is forced to server ownership.

## Stability and Collision Handling

Current stabilization includes:
- Finite suspension support forces (no infinite lift torque path).
- Body mover tuning (P/D) from Configurations with safe defaults.
- Smoothed acceleration and braking response.
- Smoothed steering yaw response.
- Slip damping to reduce lateral skate.
- Pitch/roll angular damping and clamping to reduce collision spinouts.

## Supported Configurations Values

These NumberValues can be placed under Configurations.

Core:
- Height (default 5)
- Speed (default 60)
- TurnSpeed (default 2.4)

Fallback drive tuning:
- Acceleration (default 22)
- Braking (default 30)
- SteerResponse (default 10)
- SlipDamping (default 6)
- MaxRollRate (default 8)
- MaxPitchRate (default 8)

Suspension/gyro tuning:
- SuspensionP (default 1800)
- SuspensionD (default 240)
- GyroP (default 5000)
- GyroD (default 650)

## Practical Placement Checklist

1. Tag the vehicle model with car.
2. Verify Chassis is the intended physics body.
3. Verify DriveSeat is the seat players use.
4. Add Configurations values for your handling profile.
5. Decide controller mode:
- Include LocalCarScript for custom legacy handling, or
- Omit it to use server fallback handling.
6. Test collisions with walls/curbs and tune values above.

## Troubleshooting

Car does not move:
- Check output for: "tagged as a car but has no LocalCarScript descendant".
- If this appears, fallback mode should still drive; confirm seat throttle changes in play test.
- Confirm model has required Configurations, Chassis, and DriveSeat.

Car drifts or feels loose:
- Increase SlipDamping.
- Lower TurnSpeed.
- Lower MaxRollRate / MaxPitchRate.
- Increase Braking for faster settling.

Car bounces too hard:
- Lower SuspensionP.
- Raise SuspensionD.
- Verify Height is not excessive.
