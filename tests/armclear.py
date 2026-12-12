"""The left arm against the tower and the tray: a second implementation of what safety.cho's collision_rule decides
for one arm at the left mount (docs/rounds.md, round 6), in plain Python (CI's runner has no numpy). It shares no code
with safety.cho.

The arm is the SO-101's URDF chain (cancho-robot tests/fixtures/urdf/so101_new_calib.urdf, base_link to
gripper_frame_link), its links capsules of safety.cho's radii, at the left mount (-0.135, 0.123, 0.76) with no yaw.
The tower is a capsule above the robot's centre, the tray a solid box up to the mounts' height; the tower is held
against every link but the first, the tray against the links from the third (the two mounted ones are on it).

    clearance(degrees) -> metres: the least gap less the margin; under 0 is a hit.
"""
import math

# (xyz, rpy, revolute) from base_link: shoulder_pan, shoulder_lift, elbow_flex, wrist_flex, wrist_roll, gripper frame.
CHAIN = [
    ([0.0388353, -8.97657e-09, 0.0624], [3.14159, 4.18253e-17, -3.14159], True),
    ([-0.0303992, -0.0182778, -0.0542], [-1.5708, -1.5708, 0.0], True),
    ([-0.11257, -0.028, 1.73763e-16], [-3.63608e-16, 8.74301e-16, 1.5708], True),
    ([-0.1349, 0.0052, 3.62355e-17], [4.02456e-15, 8.67362e-16, -1.5708], True),
    ([5.55112e-17, -0.0611, 0.0181], [1.5708, 0.0486795, 3.14159], True),
    ([-0.0079, -0.000218121, -0.0981274], [0.0, 3.14159, 0.0], False),
]
MOUNT = (-0.135, 0.123, 0.76)
RADII = [0.06, 0.055, 0.05, 0.05, 0.055, 0.035]  # the gripper's as measured (round 7), its capsule ending at the tip
TOWER = ((-0.135, 0.0, 0.76), (-0.135, 0.0, 1.168), 0.04)
TRAY_HALF = (0.175, 0.225)
TRAY_Z = 0.76
MARGIN = 0.01


def mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def apply(m, v):
    return [sum(m[i][k] * v[k] for k in range(3)) for i in range(3)]


def rpy(r, p, y):
    cr, sr, cp, sp, cy, sy = math.cos(r), math.sin(r), math.cos(p), math.sin(p), math.cos(y), math.sin(y)
    rx = [[1, 0, 0], [0, cr, -sr], [0, sr, cr]]
    ry = [[cp, 0, sp], [0, 1, 0], [-sp, 0, cp]]
    rz = [[cy, -sy, 0], [sy, cy, 0], [0, 0, 1]]
    return mul(rz, mul(ry, rx))


def about_z(q):
    c, s = math.cos(q), math.sin(q)
    return [[c, -s, 0], [s, c, 0], [0, 0, 1]]


def points(degrees):
    """The base, each joint's origin and the gripper frame, in the robot's frame."""
    rot = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
    at = [0.0, 0.0, 0.0]
    out = [list(at)]
    k = 0
    for xyz, r, revolute in CHAIN:
        at = [at[i] + d for i, d in enumerate(apply(rot, xyz))]
        rot = mul(rot, rpy(*r))
        if revolute:
            rot = mul(rot, about_z(math.radians(degrees[k])))
            k += 1
        out.append(list(at))
    return [[p[i] + MOUNT[i] for i in range(3)] for p in out]


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def clip(v):
    return min(1.0, max(0.0, v))


def segment_gap(p1, q1, p2, q2):
    """The least distance between two segments (Ericson 5.1.9)."""
    d1, d2, r = sub(q1, p1), sub(q2, p2), sub(p1, p2)
    a, e, f = dot(d1, d1), dot(d2, d2), dot(d2, r)
    c, b = dot(d1, r), dot(d1, d2)
    den = a * e - b * b
    s = clip((b * f - c * e) / den) if den > 1e-12 else 0.0
    t = (b * s + f) / e
    if t < 0:
        t, s = 0.0, clip(-c / a) if a > 1e-12 else 0.0
    elif t > 1:
        t, s = 1.0, clip((b - c) / a) if a > 1e-12 else 0.0
    w = [p1[i] + d1[i] * s - (p2[i] + d2[i] * t) for i in range(3)]
    return math.sqrt(dot(w, w))


def box_distance(x):
    """The signed distance from a point to the tray's box."""
    d = [abs(x[0]) - TRAY_HALF[0], abs(x[1]) - TRAY_HALF[1], abs(x[2] - TRAY_Z / 2) - TRAY_Z / 2]
    outside = math.sqrt(sum(max(v, 0.0) ** 2 for v in d))
    return outside + min(max(d), 0.0)


def box_gap(p, q):
    """The least signed distance from the segment p..q to the tray. The signed distance to a convex set is convex
    along a segment, so a ternary search finds its least to well under a micrometre."""
    lo, hi = 0.0, 1.0
    at = lambda s: box_distance([p[i] + (q[i] - p[i]) * s for i in range(3)])  # noqa: E731
    for _ in range(80):
        m1, m2 = lo + (hi - lo) / 3, hi - (hi - lo) / 3
        if at(m1) <= at(m2):
            hi = m2
        else:
            lo = m1
    return min(at(0.0), at(1.0), at((lo + hi) / 2))


def clearance(degrees):
    w = points(degrees)
    # The gripper's capsule stops one radius short of gripper_frame_link: its round end is the tip (safety.tip_link).
    length = math.dist(w[5], w[6])
    keep = (length - RADII[5]) / length if length > RADII[5] else 0.0
    w[6] = [w[5][i] + (w[6][i] - w[5][i]) * keep for i in range(3)]
    least = math.inf
    for i in range(6):
        if i > 0:
            least = min(least, segment_gap(w[i], w[i + 1], TOWER[0], TOWER[1]) - RADII[i] - TOWER[2])
        if i >= 2:
            least = min(least, box_gap(w[i], w[i + 1]) - RADII[i])
    return least - MARGIN
