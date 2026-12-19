"""Only task locations and final counts may leave Ansible."""

import json

from ansible.plugins.callback import CallbackBase


class CallbackModule(CallbackBase):
    CALLBACK_VERSION = 2.0
    CALLBACK_TYPE = "stdout"
    CALLBACK_NAME = "recap"

    def __init__(self):
        super().__init__()
        self.locations = set()

    def v2_runner_on_ok(self, result):
        if result.is_changed():
            self.v2_runner_on_failed(result)

    def v2_runner_on_failed(self, result, ignore_errors=False):
        self.locations.add(result._task.get_path())

    def v2_playbook_on_stats(self, stats):
        counts = {host: stats.summarize(host) for host in stats.processed}
        self._display.display(
            json.dumps({"stats": counts, "tasks": sorted(self.locations)})
        )
