from helpdesk_tools.inventory import collect_inventory


def test_inventory_has_the_local_machine():
    info = collect_inventory()
    assert info["ComputerName"]
    assert info["OsCaption"]
    assert int(info["LogicalProcessors"]) > 0
    assert int(info["MemoryMB"]) > 0
    assert "GB" in info["DiskSummary"]
    assert info["CollectedAtUtc"].endswith("Z")
