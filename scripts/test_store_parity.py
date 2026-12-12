import unittest
from store_parity import live_versions


class StoreParityTest(unittest.TestCase):
    def test_mac_draft_and_internal_track_do_not_count_as_mobile_releases(self):
        apple = {'data': [
            {'attributes': {'platform': 'IOS', 'versionString': '1.0.7',
                            'appStoreState': 'READY_FOR_SALE'}},
            {'attributes': {'platform': 'MAC_OS', 'versionString': '1.0.9',
                            'appStoreState': 'PREPARE_FOR_SUBMISSION'}},
            {'attributes': {'platform': 'IOS', 'versionString': '1.0.8',
                            'appStoreState': 'READY_FOR_SALE'}},
        ]}
        play = {'tracks': {'tracks': [
            {'track': 'internal', 'releases': [{'name': '1.0.9', 'status': 'completed'}]},
            {'track': 'production', 'releases': [{'name': '1.0.7', 'status': 'completed'},
                                                 {'name': '1.0.9', 'status': 'inProgress'}]},
        ]}}
        self.assertEqual(live_versions(apple, play), {
            'IOS': {'1.0.8'}, 'MAC_OS': set(), 'ANDROID': {'1.0.7'},
        })


if __name__ == '__main__':
    unittest.main()
