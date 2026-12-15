// A living face on a character's own head (live rendering/characters/characterFace.ts FACE_FRAGMENT): the
// painted face, the top-left quarter of the atlas, moved by a few numbers a frame (tools/sim/faces.ts): the
// eyes slide in their sockets, the brows and the mouth's corners lift or drop, and shaded lids close over the
// eyes. (Live's painted cartoon expressions are no longer used by any face, so they are left out.)

/** Where this character's face is painted and its colours (characterFace in faces.ts; linear). */
uniform vec4 fc_eye = vec4(0.0);
uniform vec4 fc_brow = vec4(0.0);
uniform vec4 fc_mouth = vec4(0.0);
uniform vec4 fc_hide = vec4(0.0);
uniform vec3 fc_lid_skin = vec3(1.0);
uniform vec3 fc_lash = vec3(0.0);
/** This body's face now: the lids (upper left, right, lower left, right), the look (eyes x, y, brow left, right) and
 *  tilt, smile, smirk, and 1 while there is anything to draw. */
instance uniform vec4 face_lid = vec4(0.0);
instance uniform vec4 face_look = vec4(0.0);
instance uniform vec4 face_move = vec4(0.0);

vec3 face_colour(vec3 base, sampler2D map, vec2 map_uv) {
	if (!use_map) return base;
	vec2 faceUv = map_uv;
	float faceZ = 0.0;
	float faceY = 0.0;
	bool inFace = face_move.w > 0.5 && map_uv.x < 0.5 && map_uv.y < 0.5;
	if (inFace) {
		vec2 canvas = map_uv * 2.0;
		faceZ = 0.5 - canvas.x;
		faceY = 0.5 - canvas.y;
		vec2 move = vec2(0.0);
		for (int s = 0; s < 2; s++) {
			float side = s == 0 ? -1.0 : 1.0;
			// Gaze: only the iris/interior slides inside the eye opening (leaves eyeliner, masks and glasses crisp).
			vec2 g = vec2(faceZ - side * fc_eye.x, faceY - fc_eye.y) / (fc_eye.zw * 0.88);
			float eyeMask = smoothstep(1.0, 0.38, length(g)) * (fc_hide.x == side ? 0.0 : 1.0);
			move += eyeMask * vec2(face_look.x * fc_eye.z * 0.24, face_look.y * fc_eye.w * 0.20);
			// Brows: lifted or dropped, tilted at the inner end.
			if (fc_hide.y < 0.5) {
				vec2 b = vec2(faceZ - side * (fc_eye.x + 0.005), faceY - fc_brow.x) / fc_brow.yz;
				float browMask = smoothstep(1.0, 0.5, length(b));
				float outer = clamp((side * faceZ - fc_eye.x) / 0.1, -1.0, 1.0);
				float lift = s == 0 ? face_look.z : face_look.w;
				move.y += browMask * (lift * 0.034 + face_move.x * outer * 0.014);
			}
		}
		// Mouth corners.
		if (fc_hide.z < 0.5) {
			vec2 m = vec2(faceZ, faceY - fc_mouth.x) / fc_mouth.yz;
			float mouthMask = smoothstep(1.0, 0.45, length(m));
			float u = clamp(faceZ / fc_mouth.y, -1.0, 1.0);
			float rightLift = max(u, 0.0);
			float leftLift = max(-u, 0.0);
			float smirkLift = face_move.z > 0.0 ? face_move.z * rightLift - face_move.z * 0.35 * leftLift : -face_move.z * leftLift + face_move.z * 0.35 * rightLift;
			move.y += mouthMask * (face_move.y * 0.09 * u * u - face_move.y * 0.015 + smirkLift * 0.07);
		}
		faceUv = vec2(0.5 - (faceZ - move.x), 0.5 - (faceY - move.y)) * 0.5;
	}
	vec3 colour = base * texture(map, faceUv).rgb;
	if (inFace) {
		// Real curved eyelids: pinned at the inner/outer eye corners so the upper lid arcs down over
		// the spherical eye contour, with gentle lower-lid rise, soft anti-aliased edges, 3D dome
		// shading, subtle upper crease, eyeball cast shadow, and a tapered lash line.
		for (int s = 0; s < 2; s++) {
			float side = s == 0 ? -1.0 : 1.0;
			float top = s == 0 ? face_lid.x : face_lid.y;
			float bottom = s == 0 ? face_lid.z : face_lid.w;
			if (fc_hide.x == side || (top <= 0.002 && bottom <= 0.002)) continue;
			vec2 p = vec2(faceZ - side * fc_eye.x, faceY - fc_eye.y) / fc_eye.zw;
			if (abs(p.x) > 1.22 || abs(p.y) > 1.28) continue;
			float x = clamp(p.x, -1.0, 1.0);
			float arch = max(0.0, 1.0 - x * x);
			// Almond-oval eye contour: smoothly curved across the iris, pinched cleanly at the corners.
			float curve = mix(arch, sqrt(arch + 0.0001), 0.34);
			float yCorner = -0.06;
			float rimTop = yCorner + 1.12 * curve;
			float rimBot = yCorner - 1.00 * curve;
			// Softly anti-aliased eye opening mask (zero outside the eye socket: never touches brows/masks/glasses).
			float inTop = 1.0 - smoothstep(rimTop - 0.08, rimTop + 0.14, p.y);
			float inBot = smoothstep(rimBot - 0.14, rimBot + 0.08, p.y);
			float inX = 1.0 - smoothstep(0.96, 1.16, abs(p.x));
			float inside = inTop * inBot * inX;
			if (inside <= 0.001) continue;

			// Where upper and lower lids meet when closed: gentle downward arc at rest,
			// rising softly toward midline when the cheek pushes up (smile/wink/wince).
			float cheekPush = clamp(bottom, 0.0, 1.0);
			float meetArc = mix(-0.28, 0.12, cheekPush);
			float upperArc = mix(1.16, meetArc, top);
			// Lower lid rises softly to meet the upper lid during a blink, or lifts on cheek push.
			float lowerClose = max(cheekPush * 0.85, smoothstep(0.35, 1.0, top));
			float lowerArc = min(upperArc, mix(-1.04, meetArc, clamp(lowerClose, 0.0, 1.0)));

			float yTop = yCorner + upperArc * curve;
			float yBot = yCorner + lowerArc * curve;

			// Soft anti-aliased lid edges; additive sum guarantees zero seam bleed when lids meet.
			float upperCover = smoothstep(yTop - 0.055, yTop + 0.055, p.y);
			float lowerCover = smoothstep(yBot + 0.055, yBot - 0.055, p.y);
			float covered = clamp(upperCover + lowerCover, 0.0, 1.0);

			// 3D eyelid volume shading: spherical dome highlight, upper orbital AO, delicate crease.
			float lidSpan = max(0.28, rimTop - yTop);
			float lidT = clamp((p.y - yTop) / lidSpan, 0.0, 1.0);
			float dome = 1.0 + 0.055 * curve * sin(lidT * 3.14159);
			float socketAo = mix(1.0, 0.84, smoothstep(0.55, 1.0, lidT));
			float creaseBand = 1.0 - smoothstep(0.0, 0.16, abs(lidT - 0.34));
			float crease = 1.0 - 0.10 * creaseBand * smoothstep(0.32, 0.82, top) * curve;
			float lowerShade = mix(1.0, 0.92, lowerCover * (1.0 - upperCover));
			vec3 warmShadow = vec3(0.95, 0.88, 0.86);
			vec3 lidColor = (base * fc_lid_skin) * dome * mix(warmShadow, vec3(1.0), socketAo) * socketAo * crease * lowerShade;

			// Soft shadow cast by the descending upper lid onto the eyeball right under the lash margin.
			float castDist = yTop - p.y;
			float castMask = smoothstep(0.34, 0.0, castDist) * smoothstep(-0.04, 0.04, castDist);
			float castStrength = castMask * (1.0 - covered) * smoothstep(0.06, 0.45, top) * inside * 0.24;
			colour *= (1.0 - castStrength);

			// Blend shaded eyelid skin over the covered eye interior.
			colour = mix(colour, lidColor, covered * inside);

			// Tapered curved lash line along the upper lid edge (thickest center/outer, zero at corners).
			float outerBias = 1.0 + 0.20 * clamp(side * x, -0.5, 1.0);
			float lashWidth = (0.062 + 0.032 * smoothstep(0.35, 1.0, top)) * outerBias * smoothstep(0.0, 0.32, curve);
			float lashDist = abs(p.y - (yTop + 0.014));
			float lashEdge = 1.0 - smoothstep(lashWidth * 0.42, lashWidth + 0.045, lashDist);
			float lashAlpha = lashEdge * smoothstep(0.06, 0.34, top) * inside * 0.90;
			colour = mix(colour, base * fc_lash, lashAlpha);
		}
	}
	return colour;
}
