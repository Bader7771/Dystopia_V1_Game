class_name HandPoses
extends RefCounted
## Flexion in degrees, thumb through pinky, from proximal to distal.
## Spread is signed toward the thumb. Opposition rotates the thumb pad toward the fingers.
## Blender's review_hand_grips.py reads the same pose data.

const POSES := {
	"relaxed": {
		"flex": [[10, 7, 8], [16, 19, 8], [19, 23, 9], [22, 26, 10], [27, 30, 13]],
		"spread": [0, 3, 0, -2, -5], "opposition": 4
	},
	"handle": {
		"flex": [[32, 20, 23], [60, 72, 26], [64, 76, 28], [65, 78, 30], [70, 73, 27]],
		"spread": [0, 2, 0, -2, -3], "opposition": 26
	},
	"stock": {
		"flex": [[23, 15, 18], [37, 45, 18], [43, 54, 22], [49, 58, 25], [56, 63, 27]],
		"spread": [0, 1, 0, -2, -4], "opposition": 19
	},
	"trigger": {
		"flex": [[28, 18, 23], [36, 48, 16], [67, 72, 26], [66, 76, 28], [68, 72, 26]],
		"spread": [0, 3, 0, -2, -3], "opposition": 26
	},
	"edge": {
		"flex": [[20, 14, 18], [32, 46, 18], [36, 46, 18], [37, 44, 20], [42, 42, 20]],
		"spread": [0, 2, 0, -2, -4], "opposition": 20
	},
	"cradle": {
		"flex": [[19, 13, 18], [28, 36, 14], [30, 37, 15], [36, 40, 17], [40, 43, 18]],
		"spread": [0, 5, 0, -4, -7], "opposition": 17
	},
	"packet": {
		"flex": [[24, 16, 18], [43, 55, 21], [46, 60, 21], [49, 62, 22], [53, 61, 24]],
		"spread": [0, 3, 0, -2, -4], "opposition": 21
	},
	"cigarette": {
		"flex": [[12, 10, 13], [23, 24, 11], [27, 26, 13], [60, 66, 25], [68, 67, 27]],
		"spread": [0, 1, 2, -3, -5], "opposition": 12
	},
	"pinch": {
		"flex": [[33, 21, 23], [42, 43, 20], [44, 45, 17], [58, 63, 25], [65, 66, 26]],
		"spread": [0, -2, 0, -2, -4], "opposition": 31
	}
}


static func get_pose(style: StringName) -> Dictionary:
	return POSES.get(String(style), POSES.handle)
