//! AGPL-v3 Free and Open Source Jiggle Physics Implementation.
//! Copyright (C) 2026  ReversedRooms

chest: Chest,
clavicles: Clavicles,

const Physics = @This();
const std = @import("std");
const GameAssembly = @import("../GameAssembly.zig");
const Animator = GameAssembly.Animator;
const Quaternion = GameAssembly.Quaternion;
const Avatar = @import("../Avatar.zig");

pub const Chest = struct {
    angle_p: [2]f32,
    angle_y: [2]f32,
    vel_p: [2]f32,
    vel_y: [2]f32,

    const stiffness: f32 = 122.0;
    const damping: f32 = 3.2;
    const max_up_rad: f32 = std.math.degreesToRadians(12.0);
    const max_down_rad: f32 = std.math.degreesToRadians(4.5);

    fn update(
        chest: *Chest,
        dt: f32,
        override_bones: *std.ArrayList(Animator.BoneOverrideData),
    ) void {
        const h = @min(dt, 0.033);

        for (
            &chest.vel_p,
            &chest.vel_y,
            &chest.angle_p,
            &chest.angle_y,
            Avatar.breasts,
            0..,
        ) |*vel_p, *vel_y, *angle_p, *angle_y, *breast_config, index| {
            const mirror: f32 = if (index == 0) 1 else -1;

            const kp = if (angle_p.* < 0.0) stiffness * 1.85 else stiffness;
            const cross_couple = angle_p.* * 70.0 * mirror;

            const fp = -kp * angle_p.* - damping * vel_p.*;
            const fy = -(stiffness * 0.85) * angle_y.* - (damping * 0.85) * vel_y.* + cross_couple;

            vel_p.* += fp * h;
            vel_y.* += fy * h;

            angle_p.* += vel_p.* * h;
            if (angle_p.* < -max_down_rad) {
                angle_p.* = -max_down_rad;

                if (vel_p.* < 0.0) {
                    vel_p.* = -vel_p.* * 0.75;
                }
            } else if (angle_p.* > max_up_rad) {
                angle_p.* = max_up_rad;

                if (vel_p.* > 0.0) {
                    vel_p.* *= 0.4;
                }
            }

            angle_y.* = std.math.clamp(angle_y.* + vel_y.* * h, -max_up_rad, max_up_rad);

            const delta: Quaternion = .multiply(
                .multiply(
                    .fromZ(-angle_p.*),
                    .fromY(angle_y.*),
                ),
                .fromX(angle_y.* * 0.5),
            );

            var breast = breast_config.*;
            breast.rotation = .multiply(breast.rotation, delta);
            override_bones.appendAssumeCapacity(breast);
        }
    }
};

pub const Clavicles = struct {
    angle: f32,
    vel: f32,

    const stiffness: f32 = 195.0;
    const damping: f32 = 3.8;
    const max_rad: f32 = std.math.degreesToRadians(1.6);

    fn update(
        clavicles: *Clavicles,
        dt: f32,
        override_bones: *std.ArrayList(Animator.BoneOverrideData),
    ) void {
        const h = @min(dt, 0.033);
        const f = -stiffness * clavicles.angle - damping * clavicles.vel;

        clavicles.vel += f * h;
        clavicles.angle = std.math.clamp(clavicles.angle + clavicles.vel * h, -max_rad, max_rad);

        const shake: Quaternion = .fromZ(clavicles.angle);

        for (Avatar.clavicles) |clavicle_config| {
            var clavicle = clavicle_config;
            clavicle.rotation = .multiply(shake, clavicle.rotation);
            override_bones.appendAssumeCapacity(clavicle);
        }
    }
};

pub fn step(physics: *Physics, foot: Avatar.Movement.Foot, smooth_factor: f32) void {
    const clavicle_damp_factor = 1.0 / (1.0 + @abs(physics.clavicles.vel) * 0.4);
    physics.clavicles.vel += -0.45 * smooth_factor * clavicle_damp_factor;

    const l_gain: f32, const r_gain: f32 = switch (foot) {
        .left => .{ 1.15, 0.88 },
        .right => .{ 0.88, 1.15 },
    };

    const side_dir: f32 = switch (foot) {
        .left => -1,
        .right => 1,
    };

    const base_push = 1.35 * smooth_factor;

    for (&physics.chest.vel_p, &physics.chest.vel_y, 0..) |*vel_p, *vel_y, bone_index| {
        const gain = if (bone_index == 0) l_gain else r_gain;
        const out_dir: f32 = if (bone_index == 0) -1.0 else 1.0;

        const damp_factor = 1.0 / (1.0 + @abs(vel_p.*) * 0.25);
        vel_p.* += base_push * gain * damp_factor;
        vel_y.* += (0.32 * side_dir + 0.25 * out_dir) * smooth_factor * damp_factor;
    }
}

pub fn update(
    physics: *Physics,
    dt: f32,
    override_bones: *std.ArrayList(Animator.BoneOverrideData),
) void {
    physics.chest.update(dt, override_bones);
    physics.clavicles.update(dt, override_bones);
}
