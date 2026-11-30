import pytest

from abordo.db import ConditionFailed, Table, TxCanceled


def test_put_get_query_y_tipos(aws):
    db = Table(aws)
    db.put({"pk": "A", "sk": "1", "lat": 19.4326077, "n": 5, "blob": b"\x00\x01", "x": None, "gsi1pk": "G", "gsi1sk": "a"})
    it = db.get("A", "1")
    assert it["lat"] == 19.4326077 and it["n"] == 5 and it["blob"] == b"\x00\x01" and "x" not in it
    assert [i["sk"] for i in db.query("G", index="gsi1", sk=("begins", "a"))] == ["1"]


def test_condiciones_y_contador(aws):
    db = Table(aws)
    db.put({"pk": "A", "sk": "1"}, condition="attribute_not_exists(pk)")
    with pytest.raises(ConditionFailed):
        db.put({"pk": "A", "sk": "1"}, condition="attribute_not_exists(pk)")
    assert [db.next_id("t"), db.next_id("t"), db.next_id("u")] == [1, 2, 1]


def test_transaccion_atomica_y_razones(aws):
    db = Table(aws)
    db.put({"pk": "LOCK", "sk": "1"})
    ops = [db.op_put({"pk": "X", "sk": "1"}), db.op_put({"pk": "LOCK", "sk": "1"}, condition="attribute_not_exists(pk)")]
    with pytest.raises(TxCanceled) as e:
        db.transact(ops)
    assert not e.value.failed(0) and e.value.failed(1)
    assert db.get("X", "1") is None  # nada se escribió


def test_query_rangos_orden_y_limite(aws):
    db = Table(aws)
    for i in range(1, 6):
        db.put({"pk": "S", "sk": f"PAY#{i:010d}", "seq": i})
    assert [i["seq"] for i in db.query("S", sk=("gt", "PAY#0000000002"))] == [3, 4, 5]
    assert [i["seq"] for i in db.query("S", sk=("begins", "PAY#"), forward=False, limit=2)] == [5, 4]
    assert db.query("S", count_only=True) == 5
