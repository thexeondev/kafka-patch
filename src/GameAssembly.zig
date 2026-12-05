const GameAssembly = @This();
const std = @import("std");
const assert = std.debug.assert;

const nt = @import("nt.zig");
const Interception = @import("Interception.zig");

handle: std.os.windows.PVOID,

pub const LoadError = error{LoadDllFailed};

pub var instance: GameAssembly = undefined;

pub fn load(syscall: *nt.Syscall) LoadError!GameAssembly {
    const w = std.os.windows;

    return switch (w.ntdll.LdrLoadDll(
        null, // DllPath
        null, // DllCharacteristics
        &.initZ(&.{ 'G', 'a', 'm', 'e', 'A', 's', 's', 'e', 'm', 'b', 'l', 'y', '.', 'd', 'l', 'l' }),
        &instance.handle,
    )) {
        .SUCCESS => instance,
        else => |status| syscall.fail(error.LoadDllFailed, status),
    };
}

const Offsets = struct {
    IsLoadMHYBase: usize,
    @"System.Runtime.InteropServices.Marshal::PtrToStringAnsi": usize,
    @"Foundation.Assets::SetLoginSettingByJson": usize,
    @"MiHoYo.SDK.SDKDelegate.LoadFileDelegate::Invoke": usize,
    sdk_rsa_keys: []const usize,
    crypto_str: usize,
    @"MiHoYo.SDK.DeviceFPManager::GetDeviceFP": usize,
    static_table: usize,
    @"System.Security.Cryptography.RSA::Create": usize,
    @"System.Security.Cryptography.RSA::FromXmlString": usize,
    @"Foundation.RSAUtil::PublicRsaKey": usize,
    dither_alpha_strings: []const usize,

    @"CharacterModelComponent::GetUnknownMovementVector": usize,
    GetUnknownMovementVector_return_address: usize,
    @"CharacterModelComponent.ModelPrefabFullPath": usize,
    @"CharacterModelComponent::get_FaceDir": usize,
    @"CharacterModelComponent::get_Position": usize,
    @"CharacterModelComponent::set_Position": usize,
    @"AMLegIK::SetFootControlParam": usize,
    @"AMLegIK.deltaTime": usize,
    @"AMLegIK.animator": usize,
    @"UnityEngine.Object::get_name": usize,
    @"UnityEngine.Transform::get_Parent": usize,
    @"UnityEngine.Transform::get_childCount": usize,
    @"UnityEngine.Transform::GetChild": usize,
    @"UnityEngine.GameObject::get_transform": usize,
    @"UnityEngine.Component::get_gameObject": usize,
    @"UnityEngine.Animator::AddBoneTransformOverrides": usize,
    @"UnityEngine.Animator::ComputeBonePathHash": usize,
    @"UnityEngine.Animator::get_avatarRoot": usize,
    @"UnityEngine.Animator::ClearBoneTransformOverrides": usize,

    pub const Tag = std.meta.FieldEnum(Offsets);
};

const offsets: Offsets = @import("offsets.zon");

pub inline fn add(g: GameAssembly, offset: Offsets.Tag) usize {
    return @intFromPtr(g.handle) + @field(offsets, @tagName(offset));
}

pub inline fn addMany(
    g: GameAssembly,
    tag: Offsets.Tag,
) [@field(offsets, @tagName(tag)).len]usize {
    const group = @field(offsets, @tagName(tag));
    var addresses: [group.len]usize = undefined;

    for (group, &addresses) |offset_value, *address|
        address.* = @intFromPtr(g.handle) + offset_value;

    return addresses;
}

pub const String = opaque {
    pub fn allocZ(content: [*:0]const u8) *String {
        const ptrToStringAnsi: *const fn ([*:0]const u8) callconv(.c) *String =
            @ptrFromInt(instance.add(.@"System.Runtime.InteropServices.Marshal::PtrToStringAnsi"));

        return ptrToStringAnsi(content);
    }

    pub fn slice(string: *const String) []const u16 {
        const len = @as(*u32, @ptrFromInt(@intFromPtr(string) + 16)).*;
        return @as([*]u16, @ptrFromInt(@intFromPtr(string) + 20))[0..len];
    }

    pub fn format(string: *const String, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{f}", .{std.unicode.fmtUtf16Le(string.slice())});
    }
};

pub const Assets = opaque {
    pub fn setLoginSettingByJson(json: [:0]const u8) void {
        const setLoginSettingByJsonImpl: *const fn (*const String) callconv(.c) void =
            @ptrFromInt(instance.add(.@"Foundation.Assets::SetLoginSettingByJson"));
        setLoginSettingByJsonImpl(.allocZ(json.ptr));
    }
};

pub const RsaUtil = opaque {
    pub fn setPublicRsaKey(rsa: *anyopaque) void {
        const statics: **anyopaque = @ptrFromInt(instance.add(.static_table));
        @as(**anyopaque, @ptrFromInt(@intFromPtr(statics.*) +
            offsets.@"Foundation.RSAUtil::PublicRsaKey")).* = rsa;
    }
};

pub const Vector3 = extern struct {
    x: f32,
    y: f32,
    z: f32,

    pub fn splat(value: f32) Vector3 {
        return .{ .x = value, .y = value, .z = value };
    }
};

pub const Quaternion = extern struct {
    x: f32,
    y: f32,
    z: f32,
    w: f32,

    pub fn multiply(a: Quaternion, b: Quaternion) Quaternion {
        return .{
            .w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
            .x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            .y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            .z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        };
    }

    pub fn fromX(rad: f32) Quaternion {
        const h = rad * 0.5;
        return .{ .x = @sin(h), .y = 0.0, .z = 0.0, .w = @cos(h) };
    }

    pub fn fromY(rad: f32) Quaternion {
        const h = rad * 0.5;
        return .{ .x = 0.0, .y = @sin(h), .z = 0.0, .w = @cos(h) };
    }

    pub fn fromZ(rad: f32) Quaternion {
        const h = rad * 0.5;
        return .{ .x = 0.0, .y = 0.0, .z = @sin(h), .w = @cos(h) };
    }
};

pub const AssetPath = opaque {
    pub fn getHash(path: *AssetPath) u64 {
        const ptr: *u64 = @ptrFromInt(@intFromPtr(path) + 8);
        return ptr.*;
    }
};

pub const CharacterModelComponent = opaque {
    pub var get_unknown_movement_vector: ?Interception.Preserved = null;

    pub fn getUnknownMovementVector(comp: *CharacterModelComponent, retstr: *Vector3) void {
        const actualFn: *const fn (*Vector3, *CharacterModelComponent) callconv(.c) void =
            @ptrFromInt(fnEntry(
                &get_unknown_movement_vector,
                .@"CharacterModelComponent::GetUnknownMovementVector",
            ));

        actualFn(retstr, comp);
    }

    pub fn getModelPrefabFullPath(comp: *CharacterModelComponent) *AssetPath {
        return @ptrFromInt(@intFromPtr(comp) +
            offsets.@"CharacterModelComponent.ModelPrefabFullPath");
    }

    pub fn getPosition(comp: *CharacterModelComponent) Vector3 {
        const actualFn: *const fn (*Vector3, *CharacterModelComponent) callconv(.c) void =
            @ptrFromInt(instance.add(.@"CharacterModelComponent::get_Position"));

        var result: Vector3 = undefined;
        actualFn(&result, comp);

        return result;
    }

    pub fn setPosition(comp: *CharacterModelComponent, value: *Vector3) void {
        const actualFn: *const fn (*CharacterModelComponent, *Vector3) callconv(.c) void =
            @ptrFromInt(instance.add(.@"CharacterModelComponent::set_Position"));

        actualFn(comp, value);
    }

    pub fn getFaceDir(comp: *CharacterModelComponent) f32 {
        const actualFn: *const fn (*CharacterModelComponent) callconv(.c) f32 =
            @ptrFromInt(instance.add(.@"CharacterModelComponent::get_FaceDir"));

        return actualFn(comp);
    }
};

pub const AmLegIk = opaque {
    pub var set_foot_control_param: ?Interception.Preserved = null;

    pub fn setFootControlParam(
        ik: *AmLegIk,
        foot_index: i32,
        target_pos: *Vector3,
        target_rot: *Quaternion,
    ) void {
        const entry_address = fnEntry(&set_foot_control_param, .@"AMLegIK::SetFootControlParam");
        const actualFn: *const fn (*AmLegIk, i32, *Vector3, *Quaternion) callconv(.c) void =
            @ptrFromInt(entry_address);

        actualFn(ik, foot_index, target_pos, target_rot);
    }

    pub fn getDeltaTime(ik: *AmLegIk) f32 {
        const dt: *f32 = @ptrFromInt(@intFromPtr(ik) + offsets.@"AMLegIK.deltaTime");
        return dt.*;
    }

    pub fn getAnimator(ik: *AmLegIk) *Animator {
        const ani: **Animator = @ptrFromInt(@intFromPtr(ik) + offsets.@"AMLegIK.animator");
        return ani.*;
    }
};

pub const Animator = opaque {
    pub const BoneOverrideData = extern struct {
        path_hash: u32,
        flags: u32 = 1,
        padding: u64 = 0,
        translation: Vector3,
        padding0: f32 = 0,
        rotation: Quaternion,
        scale: Vector3 = .splat(1),
        padding1: f32 = 0,

        comptime {
            assert(@sizeOf(BoneOverrideData) == 64);
        }
    };

    pub fn addBoneTransformOverrides(ani: *Animator, data: []const BoneOverrideData) void {
        const actualFn: *const fn (*Animator, [*]const BoneOverrideData, u32) callconv(.c) void =
            @ptrFromInt(instance.add(.@"UnityEngine.Animator::AddBoneTransformOverrides"));

        actualFn(ani, data.ptr, @intCast(data.len));
    }

    pub fn clearBoneTransformOverrides(ani: *Animator) void {
        const actualFn: *const fn (*Animator) callconv(.c) void =
            @ptrFromInt(instance.add(.@"UnityEngine.Animator::ClearBoneTransformOverrides"));

        actualFn(ani);
    }

    pub fn computeBonePathHash(ani: *Animator, bone: *Transform) u32 {
        const actualFn: *const fn (*Animator, *Transform) callconv(.c) u32 =
            @ptrFromInt(instance.add(.@"UnityEngine.Animator::ComputeBonePathHash"));

        return actualFn(ani, bone);
    }

    pub fn getAvatarRoot(ani: *Animator) *Transform {
        const actualFn: *const fn (*Animator) callconv(.c) *Transform =
            @ptrFromInt(instance.add(.@"UnityEngine.Animator::get_avatarRoot"));

        return actualFn(ani);
    }

    pub fn getGameObject(ani: *Animator) *GameObject {
        const actualFn: *const fn (*Animator) callconv(.c) *GameObject =
            @ptrFromInt(instance.add(.@"UnityEngine.Component::get_gameObject"));

        return actualFn(ani);
    }
};

pub const Transform = opaque {
    pub fn getName(t: *Transform) *const String {
        const actualFn: *const fn (*Transform) callconv(.c) *const String =
            @ptrFromInt(instance.add(.@"UnityEngine.Object::get_name"));

        return actualFn(t);
    }

    pub fn getParent(t: *Transform) ?*Transform {
        const actualFn: *const fn (*Transform) callconv(.c) ?*Transform =
            @ptrFromInt(instance.add(.@"UnityEngine.Transform::get_Parent"));

        return actualFn(t);
    }

    pub fn getChildCount(t: *Transform) i32 {
        const actualFn: *const fn (*Transform) callconv(.c) i32 =
            @ptrFromInt(instance.add(.@"UnityEngine.Transform::get_childCount"));

        return actualFn(t);
    }

    pub fn getChild(t: *Transform, index: i32) *Transform {
        const actualFn: *const fn (*Transform, i32) callconv(.c) *Transform =
            @ptrFromInt(instance.add(.@"UnityEngine.Transform::GetChild"));

        return actualFn(t, index);
    }
};

pub const GameObject = opaque {
    pub fn getTransform(go: *GameObject) *Transform {
        const actualFn: *const fn (*GameObject) callconv(.c) *Transform =
            @ptrFromInt(instance.add(.@"UnityEngine.GameObject::get_transform"));

        return actualFn(go);
    }
};

fn fnEntry(
    interception_maybe: *const ?Interception.Preserved,
    comptime offset: Offsets.Tag,
) usize {
    return if (interception_maybe.*) |*interception|
        interception.original_fn_entry
    else
        instance.add(offset);
}
