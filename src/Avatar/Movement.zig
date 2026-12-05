remaining_time: f32,
step_progress: f32,
transition: f32,
is_foot_grounded: [2]bool,

const Movement = @This();
const std = @import("std");
const Avatar = @import("../Avatar.zig");
const GameAssembly = @import("../GameAssembly.zig");

const step_height: f32 = 0.11;
const step_inward: f32 = 0.085;
const step_width: f32 = 0.28;

const step_speed: f32 = 0.6;
const step_fade_in: f32 = 2.8;
const step_fade_out: f32 = 1.5;

const grounded_time: f32 = 0.65;
const ungrounded_time: f32 = 1.0 - grounded_time;

const transition_edge: f32 = 0.001;

pub const Foot = enum(i32) {
    left = 0,
    right = 1,
};

/// Start (or keep) the "animation".
pub fn animate(m: *Movement) void {
    m.remaining_time = 0.16;
}

/// Returns whether the character is currently changing its position.
fn isMoving(m: *Movement) bool {
    return m.remaining_time != 0;
}

fn getSmoothFactor(m: *const Movement) f32 {
    return m.transition * m.transition * (3 - (2 * m.transition));
}

fn getProgressForFoot(m: *const Movement, foot: Foot) f32 {
    return switch (foot) {
        .left => m.step_progress,
        .right => @mod(m.step_progress + 0.5, 1),
    };
}

pub fn update(m: *Movement, dt: f32, physics: *Avatar.Physics) void {
    defer m.remaining_time = @max(0, m.remaining_time - dt);

    if (m.isMoving()) {
        m.transition = @min(1, m.transition + step_fade_in * dt);
    } else {
        m.transition = @max(0, m.transition - step_fade_out * dt);
        if (m.transition == 0) m.step_progress = 0;
    }

    if (m.transition > transition_edge) {
        const step_dist = (2 * step_width) / grounded_time;
        const speed_factor: f32 = if (m.isMoving()) 1 else m.getSmoothFactor();

        m.step_progress =
            @mod(m.step_progress + ((step_speed * dt) / step_dist) * speed_factor, 1);
    }

    for (std.enums.values(Foot), &m.is_foot_grounded) |foot, *grounded_prev| {
        const footstep_progress = m.getProgressForFoot(foot);
        const grounded_new = footstep_progress < grounded_time;
        defer grounded_prev.* = grounded_new;

        if (grounded_new and !grounded_prev.*) {
            physics.step(foot, m.getSmoothFactor());
        }
    }
}

pub fn adjustFootPositionForIk(m: *Movement, foot: Foot, pos: *GameAssembly.Vector3) void {
    if (m.transition <= transition_edge) return;

    const footstep_progress = m.getProgressForFoot(foot);
    const smooth_factor = m.getSmoothFactor();

    const dir_x: f32 = switch (foot) {
        .left => -1,
        .right => 1,
    };

    if (m.is_foot_grounded[@intCast(@backingInt(foot))]) {
        const progress = footstep_progress / grounded_time;
        const delta_z = step_width * (1 - (2 * progress));
        pos.z += delta_z * smooth_factor;

        pos.x += -dir_x * step_inward * smooth_factor;
    } else {
        const t = (footstep_progress - grounded_time) / ungrounded_time;
        const t2 = t * t;
        const t3 = t * t * t;

        const m0 = -2 * (ungrounded_time / grounded_time);
        const h00 = 2 * t3 - 3 * t2 + 1;
        const h10 = t3 - 2 * t2 + t;
        const h01 = -2 * t3 + 3 * t2;
        const h11 = t3 - t2;

        const delta_z = step_width * (h00 * -1 + h10 * m0 + h01 * 1 + h11 * m0);
        pos.z += delta_z * smooth_factor;

        const step_outward = @sin(t * std.math.pi) * 0.055;
        const delta_x = (-dir_x * step_inward) + (dir_x * step_outward);
        pos.x += delta_x * smooth_factor;

        pos.y += @sin(t * std.math.pi) * step_height * smooth_factor;
    }
}
