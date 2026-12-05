physics: Physics,
movement: Movement,

const Avatar = @This();

pub const Physics = @import("Avatar/Physics.zig");
pub const Movement = @import("Avatar/Movement.zig");

const std = @import("std");
const GameAssembly = @import("GameAssembly.zig");
const Animator = GameAssembly.Animator;

pub const init: Avatar = .{
    .physics = .{
        .chest = .{
            .angle_p = @splat(0),
            .angle_y = @splat(0),
            .vel_p = @splat(0),
            .vel_y = @splat(0),
        },
        .clavicles = .{
            .angle = 0,
            .vel = 0,
        },
    },
    .movement = .{
        .remaining_time = 0,
        .step_progress = 0,
        .transition = 0,
        .is_foot_grounded = @splat(true),
    },
};

const bones_idle: []const Animator.BoneOverrideData = @import("Avatar/bones_idle.zon");

pub const breasts: []const Animator.BoneOverrideData = &.{
    .{
        .path_hash = 4045273589,
        .translation = .{ .x = -0.07401962, .y = 0.006672859, .z = 0.04459025 },
        .rotation = .{ .x = -0.63961434, .y = 0.76513654, .z = 0.06539887, .w = 0.034388393 },
    },
    .{
        .path_hash = 3338411622,
        .translation = .{ .x = -0.07401962, .y = 0.0066730496, .z = -0.044590153 },
        .rotation = .{ .x = -0.6396145, .y = 0.7651364, .z = -0.06539905, .w = -0.03438767 },
    },
};

pub const clavicles: []const Animator.BoneOverrideData = &.{
    .{
        .path_hash = 2776767810,
        .translation = .{ .x = -0.17645477, .y = -0.052343406, .z = 0.018868113 },
        .rotation = .{ .x = 0.6413984, .y = -0.010137471, .z = -0.7670882, .w = 0.009006771 },
    },
    .{
        .path_hash = 2632297497,
        .translation = .{ .x = -0.17645462, .y = -0.05234327, .z = -0.018868411 },
        .rotation = .{ .x = -0.6449802, .y = -0.00025567334, .z = -0.7641992, .w = 0.00034526698 },
    },
};

pub fn update(avatar: *Avatar, dt: f32, animator: *Animator) void {
    animator.clearBoneTransformOverrides();
    animator.addBoneTransformOverrides(bones_idle);

    var bones_buffer: [128]Animator.BoneOverrideData = undefined;
    var bones: std.ArrayList(Animator.BoneOverrideData) = .initBuffer(&bones_buffer);

    avatar.movement.update(dt, &avatar.physics);
    avatar.physics.update(dt, &bones);
    animator.addBoneTransformOverrides(bones.items);
}
