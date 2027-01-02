"""Offline checks of the casino builder. Uses synthetic buffers and no game process."""
import math
from pathlib import Path
import re
import struct
import unittest
from unittest.mock import patch

if __package__:
    from . import build_all, gen_meshes as meshes
else:
    import build_all
    import gen_meshes as meshes


class CasinoAssets(unittest.TestCase):
    def test_door_interactions_change_only_the_vertical_span(self):
        buf = bytearray(196608)
        rows = [(-32.290154, 2.215703, -32.652960, 1.219843),
                (-32.652977, 1.219610, -33.015785, .223750)]
        for i, (x, y, a, b) in enumerate(rows):
            p = 157392 + 64*i
            struct.pack_into('<8f', buf, p, x,y,-10.887855,x,a,b,-8.627885,a)
            struct.pack_into('<II', buf, p+48, 4,1)
        expected = bytearray(buf)
        for i in (0, 1):
            for offset in (8, 24):
                p = 157392 + 64*i + offset
                struct.pack_into('<f', expected, p, struct.unpack_from('<f', buf, p)[0]-32)
        self.assertEqual(build_all.clear_signed_door_interaction(bytes(buf)), expected)
        for bad in (buf[:-1], bytes(len(buf))):
            with self.assertRaises(ValueError):
                build_all.clear_signed_door_interaction(bad)
        buf[157392+64+48] = 3
        with self.assertRaises(ValueError):
            build_all.clear_signed_door_interaction(bytes(buf))

    def test_occluders_keep_roofs_and_neighbours(self):
        corners = [(1142.8502,-2888.6389,-.58356,1197.1381,-2863.8684,18.31706),
                   (1143.1475,-2866.1394,5.10908,1204.1353,-2846.6687,13.30978),
                   (1199.8058,-2909.9905,-.96462,1204.8939,-2870.2205,18.33599)]
        buf = bytearray(80*5)
        for i, values in enumerate(corners):
            struct.pack_into('<3f4x3f', buf, i*80, *values)
            struct.pack_into('<f', buf, i*80+72, 1.0)
        buf[240:320] = b'Z'*80
        expected = bytearray(buf)
        for i in range(3):
            struct.pack_into('<f', expected, i*80+8, 9.2)
        with patch.object(build_all.map_types, 'Meta') as meta:
            meta.return_value.blocks = [(0x3A282E1D, 320, 0), (0, 80, 320)]
            self.assertEqual(build_all.open_casino_sightlines(bytes(buf)), expected)
            for invalid in (bytes(80), buf[:80]):
                bad = bytearray(buf)
                bad[160:240] = invalid
                with self.assertRaises(ValueError):
                    build_all.open_casino_sightlines(bytes(bad))

    def test_all_wheel_labels_match_the_game_and_ball_path(self):
        header = Path(__file__).resolve().parents[2]/'src/plugins/mod_manager_bridge/vicefix_casino_games.hpp'
        code = header.read_text(encoding='utf-8')
        for name, order in [('Euro', meshes.EURO_ORDER), ('Amer', meshes.AMER_ORDER)]:
            values = re.search(r'k'+name+r'Order\[\d+\] = \{([^}]+)\}', code).group(1)
            self.assertEqual([int(n) for n in re.findall(r'\d+', values)], list(order))
            self.assertEqual(sorted(order), list(range(len(order))))
            with patch.object(meshes, 'inscription', wraps=meshes.inscription) as labels:
                meshes.roulette_wheel(order, (890,894), (956,902))
                self.assertEqual(labels.call_count, len(order))
                for i, call in enumerate(labels.call_args_list):
                    _, label, (x, y, z), height = call.args
                    self.assertEqual(label, '00' if order[i] == 37 else str(order[i]))
                    theta = math.pi/2 - (i+.5)*math.tau/len(order)
                    self.assertAlmostEqual(x, .293*math.cos(theta))
                    self.assertAlmostEqual(y, .293*math.sin(theta))
                    self.assertGreater(z, .055)
                    self.assertGreater(math.hypot(x,y)-height/2, .238+.014)

    def test_sphere_has_no_degenerate_or_inverted_faces(self):
        ball = meshes.ObjBuilder()
        meshes.sphere(ball, 0,0,0, .014, (.85,.86,.899,.932))
        self.assertEqual(len(ball.tris), 16*9*2)
        for p,q,r,n,*_ in ball.tris:
            a, b = [[v-u for v,u in zip(t,p)] for t in (q,r)]
            cross = [a[i-2]*b[i-1]-a[i-1]*b[i-2] for i in range(3)]
            self.assertGreater(sum(x*y for x,y in zip(cross,n)), 0)
            for vertex in (p,q,r):
                self.assertAlmostEqual(math.hypot(*vertex), .014)


if __name__ == '__main__':
    unittest.main()
