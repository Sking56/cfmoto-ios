"""Offline negative controls for NAV-4E dashboard evidence."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import verify_nav4 as nav


def frame(day=False):
    grid = [234 if day else 35] * 512
    grid[335:337] = [219, 219] if day else [121, 121]
    return dict(width=800, height=400, nav4=grid, nav4Marker=False)


class DashboardChecks(unittest.TestCase):
    def test_vector_theme_uses_both_sides_when_a_bright_road_crosses_the_edge(self):
        image = frame()
        for y in (9, 10):
            image["nav4"][y * 32 + 3] = 125
        evidence = nav.Evidence("vector")
        evidence.image(image)
        self.assertEqual(evidence.tracking, 1)
        with self.assertRaises(nav.dash.PeerError):
            evidence.image(frame(day=True))

    def test_rejects_marker_wrong_size_invalid_summary_and_wrong_theme(self):
        for invalid in [dict(nav4Marker=True), dict(width=700), dict(height=384),
                        dict(nav4=[1]), dict(nav4=[256]*512), dict(nav4=[False]*512)]:
            with self.assertRaises(nav.dash.PeerError):
                nav.Evidence("live").image({**frame(), **invalid})
        with self.assertRaises(nav.dash.PeerError):
            nav.Evidence("live").image(frame(day=True))

    def test_footer_noise_does_not_pass_frozen_route(self):
        evidence = nav.Evidence("live")
        image = frame()
        with self.assertRaisesRegex(nav.dash.PeerError, "froze"):
            for i in range(52):
                image["nav4"][450:] = [i * 4] * 62
                image["nav4"][12] = i
                evidence.image(image)

    def test_gps_requires_ordered_warning_glyph_then_vehicle(self):
        evidence = nav.Evidence("gps")
        blank = frame()
        blank["nav4"][335:337] = [35, 35]
        warning = {**blank, "nav4": blank["nav4"].copy()}
        for y in (5, 6, 7):
            warning["nav4"][y*32+5] = 135
        evidence.image(warning)
        evidence.image(frame())
        evidence.image(blank)
        self.assertEqual(evidence.warning, 0)
        evidence.image(warning)
        evidence.image(frame())
        self.assertEqual((evidence.warning, evidence.recovered), (1, 1))
        with self.assertRaises(nav.dash.PeerError):
            evidence.image(warning)

    def test_declines_nonlocal_peer_or_conflicting_mode_before_socket(self):
        options = dict(bind=nav.LOOPBACK, phone=nav.LOOPBACK, ports=[20001, 20002, 20003, 20004],
                       video=True, dashboard=True, nk_route="split", nav4=lambda *_: None)
        with patch.object(nav.socket, "socket", side_effect=AssertionError("opened socket")):
            for invalid in [dict(bind="0.0.0.0"), dict(phone="192.0.2.1"), dict(nk_route="control"),
                            dict(minutes=1), dict(recovery="resume"), dict(dashboard=False)]:
                with self.assertRaises(nav.dash.PeerError):
                    nav.dash.run(**{**options, **invalid})

    def test_stale_counter_cannot_certify_motion(self):
        evidence = nav.Evidence("live")
        for _ in range(45):
            evidence.image(frame())
        evidence.keyframes = 2
        with self.assertRaisesRegex(nav.dash.PeerError, "progress"):
            evidence.validate(dict(video_frames=45, max_gap_ms=100, media_starts=2, elapsed_seconds=6),
                              dict(result="PASS", sent=45, advanced=True, reason="connectionLost"), 6)

    def test_streets_require_contrast_on_both_sides(self):
        evidence = nav.Evidence("streets")
        image = frame()
        for y in range(6, 12):
            for x in range(1, 10):
                image["nav4"][y*32+x] = 50
            for x in range(22, 31):
                image["nav4"][y*32+x] = 37
        evidence.image(image)
        self.assertEqual(evidence.street_frames, 0)
        for y in range(6, 12):
            for x in range(22, 31):
                image["nav4"][y*32+x] = 50
        evidence.image(image)
        self.assertEqual(evidence.street_frames, 1)


class CoverageChecks(unittest.TestCase):
    def test_ordered_lateral_detail_phases(self):
        evidence = nav.Evidence("coverage")
        evidence.lateral = [True] * 60 + [False] * 60 + [True] * 65
        phases = evidence.coverage_phases(60, 120)
        self.assertEqual(phases, [(35, 35), (0, 30), (45, 45)])
        with self.assertRaises(nav.dash.PeerError):
            evidence.coverage_phases(120, 60)
        with self.assertRaises(nav.dash.PeerError):
            evidence.coverage_phases(None, 120)

    def test_lateral_detail_requires_both_sides(self):
        evidence = nav.Evidence("coverage")
        image = frame()
        for y in range(6, 12):
            for x in range(1, 10):
                image["nav4"][y*32+x] = 55
        evidence.image(image)
        self.assertEqual(evidence.lateral, [False])
        for y in range(6, 12):
            for x in range(22, 31):
                image["nav4"][y*32+x] = 55
        evidence.image(image)
        self.assertEqual(evidence.lateral, [False, True])


class FreeDriveChecks(unittest.TestCase):
    def test_requires_ordered_map_guidance_map_in_one_stream(self):
        evidence = nav.Evidence("freedrive")
        evidence.frames = 200
        self.assertEqual(evidence.free_drive_phases(30, 60, 90, 110, 160), (28, 26, 26, 16, 38))
        for boundaries in [(0, 110, 160), (30, 20, 160), (30, 110, 201),
                           (None, 110, 160), (30, 110, 110), (30, 80, 160)]:
            with self.assertRaises(nav.dash.PeerError):
                evidence.free_drive_phases(boundaries[0], 60, 90, *boundaries[1:])

    def test_requires_arrival_and_single_attempt(self):
        evidence = nav.Evidence("freedrive")
        evidence.frames = evidence.tracking = 200
        evidence.changes = 20
        evidence.keyframes = 2
        metrics = dict(video_frames=200, max_gap_ms=100, media_starts=2, elapsed_seconds=20)
        sender = dict(result="PASS", sent=200, reason="connectionLost", attempts=1, arrived=True,
                      map_before_sent=30, first_guidance_sent=60, manual_map_sent=90, guidance_sent=110, map_after_sent=160)
        evidence.validate(metrics, sender, 20)
        for changes in [dict(arrived=False), dict(attempts=2), dict(guidance_sent=0)]:
            with self.assertRaises(nav.dash.PeerError):
                evidence.validate(metrics, {**sender, **changes}, 20)



class MultistopChecks(unittest.TestCase):
    def sender(self):
        return dict(result="PASS", sent=200, reason="connectionLost", attempts=1, arrivals=2,
                    leg1_sent=20, first_arrival_sent=60, leg2_sent=75,
                    second_arrival_sent=130, final_map_sent=145)

    def test_ordered_legs_and_final_map(self):
        evidence = nav.Evidence("multistop")
        evidence.frames = evidence.tracking = 200
        evidence.changes = 20
        evidence.keyframes = 2
        self.assertEqual(evidence.multistop_phases(self.sender()), (36, 51, 53))
        evidence.validate(dict(video_frames=200, max_gap_ms=100, media_starts=2, elapsed_seconds=20),
                          self.sender(), 20)

    def test_rejects_missing_arrivals_reconnect_and_reordered_legs(self):
        evidence = nav.Evidence("multistop")
        evidence.frames = evidence.tracking = 200
        evidence.changes = 20
        evidence.keyframes = 2
        metrics = dict(video_frames=200, max_gap_ms=100, media_starts=2, elapsed_seconds=20)
        for changes in [dict(arrivals=1), dict(attempts=2), dict(leg2_sent=50),
                        dict(final_map_sent=None), dict(second_arrival_sent=76)]:
            with self.assertRaises(nav.dash.PeerError):
                evidence.validate(metrics, {**self.sender(), **changes}, 20)
