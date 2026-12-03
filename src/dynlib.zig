const std = @import("std");
const mem = std.mem;
const assert = std.debug.assert;

const common = @import("common.zig");
const fatal = common.fatal;

const GameAssembly = @import("GameAssembly.zig");
const String = GameAssembly.String;

const nt = @import("nt.zig");
const debugging = @import("debugging.zig");
const Interception = @import("Interception.zig");

pub const std_options: std.Options = .{
    .logFn = debugging.logFn,
    .log_level = .debug,
};

const log = std.log.scoped(.storyteller);

var game_assembly: GameAssembly = undefined; // populated by `hookLoadMhyBase`

pub export fn DllMain(
    _: std.os.windows.HINSTANCE,
    reason: std.os.windows.DWORD,
    _: std.os.windows.LPVOID,
) callconv(.winapi) std.os.windows.BOOL {
    if (reason == 1) {
        debugging.init();

        var syscall: nt.Syscall = .init;
        hookIsLoadMhyBase(&syscall) catch |err| fatal(
            "failed to hook `IsLoadMHYBase`: {t} (NTSTATUS: 0x{X})",
            .{ err, @backingInt(syscall.status) },
        );
    }

    return .TRUE;
}

fn hookIsLoadMhyBase(syscall: *nt.Syscall) !void {
    game_assembly = try .load(syscall);
    try nt.unhookNtdll(syscall);
    _ = try Interception.replace(syscall, game_assembly.add(.IsLoadMHYBase), isLoadMhyBaseReplacement);
}

fn isLoadMhyBaseReplacement() callconv(.c) bool {
    var syscall: nt.Syscall = .init;
    if (initPatches(&syscall))
        return false
    else |err|
        fatal(
            "failed to initialize patches: {t} (NTSTATUS: 0x{X})",
            .{ err, @backingInt(syscall.status) },
        );
}

var set_login_setting_by_json: Interception = undefined;
const sdk_public_key = @embedFile("sdk_public_key.xml");

fn initPatches(syscall: *nt.Syscall) !void {
    try nt.unhookNtdll(syscall);
    try initNetworkPatches(syscall);
    try initGameplayPatches(syscall);
    ensureRsaKey();
}

fn initNetworkPatches(syscall: *nt.Syscall) !void {
    set_login_setting_by_json = try .replace(
        syscall,
        game_assembly.add(.@"Foundation.Assets::SetLoginSettingByJson"),
        setLoginSettingByJsonReplacement,
    );
    _ = try Interception.replace(
        syscall,
        game_assembly.add(.@"MiHoYo.SDK.SDKDelegate.LoadFileDelegate::Invoke"),
        loadFileDelegateInvokeReplacement,
    );
    _ = try Interception.replace(
        syscall,
        game_assembly.add(.@"MiHoYo.SDK.DeviceFPManager::GetDeviceFP"),
        getDeviceFpReplacement,
    );
    for (game_assembly.addMany(.sdk_rsa_keys)) |rsa_key|
        @as(**const String, @ptrFromInt(rsa_key)).* = .allocZ(sdk_public_key);
    var d: [44]u16 = @splat(0);
    for ([_]u16{ 27818, 40348, 47410, 27936, 51394, 33172, 51987, 8709, 44748, 23705, 45753, 21092, 57054, 52661, 369, 62630, 11725, 7496, 36921, 28271, 34880, 52645, 31515, 18214, 3108, 2077, 13490, 25459, 58590, 47504, 15163, 8951, 44748, 23705, 45753, 29284, 57054, 52661, 43266, 17556, 17415, 52254, 32830 }, 0..d.len - 1) |v, i| {
        const b: i16 = @bitCast(@as(u16, @truncate(@subWithOverflow(((i + ((i >> 31) >> 29)) & 0xF8), i).@"0")));
        d[i] = @byteSwap(v >> @as(u4, @intCast(@mod(-11 - b, 16))) | v << @as(u4, @intCast(@mod(b + 11, 16))));
    }
    @as(**const String, @ptrFromInt(game_assembly.add(.crypto_str))).* = .allocZ(@ptrCast(&d));
}

fn initGameplayPatches(syscall: *nt.Syscall) !void {
    for (game_assembly.addMany(.dither_alpha_strings)) |dither_alpha_string|
        @as(**String, @ptrFromInt(dither_alpha_string)).* = .allocZ("InvalidProperty");

    GameAssembly.CharacterModelComponent.get_unknown_movement_vector = try .replace(
        syscall,
        game_assembly.add(.@"CharacterModelComponent::GetUnknownMovementVector"),
        characterModelComponentPerformCustomMovement,
        0x13,
    );

    GameAssembly.AmLegIk.set_foot_control_param = try .replace(
        syscall,
        game_assembly.add(.@"AMLegIK::SetFootControlParam"),
        amLegIkSetFootControlParamCustom,
        0x14,
    );
}

const jinni_prefab_path_hash: u64 = 15782152840903439929;

fn characterModelComponentPerformCustomMovement(
    vector: *GameAssembly.Vector3,
    comp: *GameAssembly.CharacterModelComponent,
) callconv(.c) void {
    if (@returnAddress() == game_assembly.add(.GetUnknownMovementVector_return_address)) {
        if (comp.getModelPrefabFullPath().getHash() != jinni_prefab_path_hash)
            return comp.getUnknownMovementVector(vector);

        var pos = comp.getPosition();
        const face_dir_degs = comp.getFaceDir();
        const face_dir_rads = std.math.degreesToRadians(face_dir_degs - 90);

        const dir_factor = 0.015;
        const delta_x = @cos(face_dir_rads) * dir_factor;
        const delta_y = -(@sin(face_dir_rads) * dir_factor);

        pos.x += delta_x;
        pos.z += delta_y;
        comp.setPosition(&pos);
        custom_movement.step();
    } else {
        return comp.getUnknownMovementVector(vector);
    }
}

const Movement = struct {
    remaining_time: f32,
    step_progress: f32,
    transition: f32,

    const step_height: f32 = 0.11;
    const step_inward: f32 = 0.085;
    const step_width: f32 = 0.28;

    const step_speed: f32 = 0.6;
    const step_fade_in: f32 = 2.8;
    const step_fade_out: f32 = 1.5;

    const grounded_time: f32 = 0.65;
    const ungrounded_time: f32 = 1.0 - grounded_time;

    const transition_edge: f32 = 0.001;

    const Foot = enum(i32) {
        left = 0,
        right = 1,
    };

    /// Start (or keep) the "animation".
    fn step(m: *Movement) void {
        m.remaining_time = 0.16;
    }

    /// Returns whether the "animation" is in progress and therefore affects the feet placement.
    fn isPlaying(m: *Movement) bool {
        return m.remaining_time != 0 or m.step_progress != 0 or m.transition != 0;
    }

    /// Returns whether the character is currently changing its position.
    fn isMoving(m: *Movement) bool {
        return m.remaining_time != 0;
    }

    fn getSmoothFactor(m: *Movement) f32 {
        return m.transition * m.transition * (3 - (2 * m.transition));
    }

    fn update(m: *Movement, dt: f32) void {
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
    }

    fn apply(m: *Movement, foot: Foot, pos: *GameAssembly.Vector3) void {
        if (m.transition <= transition_edge) return;

        const footstep_progress = switch (foot) {
            .left => m.step_progress,
            .right => @mod(m.step_progress + 0.5, 1),
        };

        const smooth_factor = m.getSmoothFactor();
        const grounded = footstep_progress < grounded_time;

        const dir_x: f32 = switch (foot) {
            .left => -1,
            .right => 1,
        };

        if (grounded) {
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
};

var custom_movement: Movement = .{
    .remaining_time = 0,
    .step_progress = 0,
    .transition = 0,
};

fn amLegIkSetFootControlParamCustom(
    ik: *GameAssembly.AmLegIk,
    foot_index: i32,
    target_pos: *GameAssembly.Vector3,
    target_rot: *GameAssembly.Quaternion,
) callconv(.c) void {
    if (std.enums.fromInt(Movement.Foot, foot_index)) |foot| {
        if (custom_movement.isPlaying()) {
            if (foot == .left) custom_movement.update(ik.getDeltaTime());
            custom_movement.apply(foot, target_pos);
        }
    }

    ik.setFootControlParam(foot_index, target_pos, target_rot);
}

const server_public_key: [:0]const u8 = @embedFile("server_public_key.xml");

fn ensureRsaKey() void {
    const rsaCreate: *const fn () callconv(.c) *anyopaque =
        @ptrFromInt(game_assembly.add(.@"System.Security.Cryptography.RSA::Create"));
    const rsaFromXmlString: *const fn (*anyopaque, *const String) callconv(.c) void =
        @ptrFromInt(game_assembly.add(.@"System.Security.Cryptography.RSA::FromXmlString"));
    const rsa = rsaCreate();
    rsaFromXmlString(rsa, .allocZ(server_public_key.ptr));
    GameAssembly.RsaUtil.setPublicRsaKey(rsa);
}

const login_setting: [:0]const u8 = @embedFile("login_setting.json");

fn setLoginSettingByJsonReplacement(_: *String) callconv(.c) void {
    var syscall: nt.Syscall = .init;
    set_login_setting_by_json.revert(&syscall) catch fatal(
        "failed to revert SetLoginSettingByJson hook (NTSTATUS: 0x{X})",
        .{@backingInt(syscall.status)},
    );
    GameAssembly.Assets.setLoginSettingByJson(login_setting);
    nt.writeExecutable(
        &syscall,
        game_assembly.add(.@"Foundation.Assets::SetLoginSettingByJson"),
        &.{0xC3},
    ) catch fatal(
        "failed to nuke SetLoginSettingByJson (NTSTATUS: 0x{X})",
        .{@backingInt(syscall.status)},
    );
}

const server_pc: [:0]const u8 = @embedFile("server_pc.json");

fn loadFileDelegateInvokeReplacement(_: *anyopaque, path: *String) callconv(.c) *String {
    log.info("LoadFileDelegate::Invoke(\"{f}\")", .{std.unicode.fmtUtf16Le(path.slice())});
    return .allocZ(if (mem.eql(
        u16,
        path.slice(),
        std.unicode.utf8ToUtf16LeStringLiteral("Config/server_pc.json"),
    )) server_pc.ptr else "");
}

fn getDeviceFpReplacement(_: *anyopaque) callconv(.c) *String {
    ensureRsaKey();
    return .allocZ("Fapper");
}
