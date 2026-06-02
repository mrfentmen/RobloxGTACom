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
- Explicit wheel parts tagged CarWheel with WheelPosition attribute set to FL, FR, RL, or RR
- EngineBlock.Running (Sound)
- LocalCarScript (LocalScript) if using legacy client controller

If BodyPosition or BodyGyro is missing under Chassis, CarService auto-creates them.

## Explicit Wheel Marking

For vehicles with custom mesh hierarchies, mark the real wheel parts explicitly so CarService does not need to guess.

Recommended setup on the actual wheel BaseParts or MeshParts:
- CollectionService tag: CarWheel
- Attribute: WheelPosition
- Allowed WheelPosition values: FL, FR, RL, RR

Example:
- Front-left wheel mesh: tag CarWheel, set WheelPosition = FL
- Front-right wheel mesh: tag CarWheel, set WheelPosition = FR
- Rear-left wheel mesh: tag CarWheel, set WheelPosition = RL
- Rear-right wheel mesh: tag CarWheel, set WheelPosition = RR

Notes:
- Apply the tag/attribute to the actual wheel mesh parts only, not to the vehicle model, chassis, seat, or wheel folders.
- Existing wheel names such as FLW/FRW/RLW/RRW are still used as fallback detection, but explicit tagging is preferred.
- Use explicit wheel marking for any car whose wheels are mesh parts, are nested under generic folder names, or are not exposed through Thruster -> WheelWeld -> Part1.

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
4. Tag the four real wheel parts with CarWheel and set WheelPosition to FL/FR/RL/RR.
5. Add Configurations values for your handling profile.
6. Decide controller mode:
- Include LocalCarScript for custom legacy handling, or
- Omit it to use server fallback handling.
7. Test collisions with walls/curbs and tune values above.

## Troubleshooting

Car does not move:
- Check output for: "tagged as a car but has no LocalCarScript descendant".
- If this appears, fallback mode should still drive; confirm seat throttle changes in play test.
- Confirm model has required Configurations, Chassis, and DriveSeat.

Wheel diagnostics show 0/4 or inconsistent wheel support:
- Tag the four real wheel parts with CarWheel.
- Set WheelPosition on those parts to FL, FR, RL, and RR.
- Do not tag the chassis, seat, thrusters, or parent folders.
- If the wheel names already contain FLW/FRW/RLW/RRW, keep them, but still prefer the explicit tag + attribute contract.

Car drifts or feels loose:
- Increase SlipDamping.
- Lower TurnSpeed.
- Lower MaxRollRate / MaxPitchRate.
- Increase Braking for faster settling.

Car bounces too hard:
- Lower SuspensionP.
- Raise SuspensionD.
- Verify Height is not excessive.
