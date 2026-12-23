"""Linux encrypted transport selection and cleanup."""
import unittest
from unittest.mock import patch

from telemachus_client.config import ClientConfig
from telemachus_client.netclient import StreamClient
from telemachus_client.protocol import ProtocolError


class TransportTests(unittest.TestCase):
    def setUp(self):
        self.cfg = ClientConfig("unused.invalid", 54321, bytes(32), "receiver")

    @patch("subprocess.Popen")
    def test_rejected_ssh_never_downgrades(self, launch):
        client = StreamClient(self.cfg, ssh_host="studio-mac")
        with self.assertRaises(ProtocolError):
            client.connect()  # no child reading the socket
        argv = launch.call_args.args[0]
        self.assertEqual(argv[-3:], ["-W", "127.0.0.1:54321", "studio-mac"])
        self.assertIn("-oStrictHostKeyChecking=yes", argv)
        self.assertIn("-oBatchMode=yes", argv)
        launch.return_value.wait.assert_called_once()

    @patch("subprocess.Popen")
    def test_missing_ssh_never_downgrades(self, launch):
        launch.side_effect = FileNotFoundError()
        with self.assertRaises(ProtocolError):
            StreamClient(self.cfg, ssh_host="studio-mac").connect()

    @patch("subprocess.Popen")
    def test_alias_is_not_an_option(self, launch):
        for alias in ["", "-v", "two words"]:
            with self.assertRaises(ProtocolError):
                StreamClient(self.cfg, ssh_host=alias).connect()
        launch.assert_not_called()
