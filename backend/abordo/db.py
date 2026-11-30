"""Capa mínima sobre DynamoDB (cliente de bajo nivel): serializa/deserializa, traduce los errores de condición y
ofrece los bloques de construcción que usan los repositorios: get/put/update/delete/query/batch_get/transact y
contadores atómicos para los IDs enteros.

Diseño de claves (una sola tabla, ver README):
  pk, sk                  clave primaria de la tabla
  gsi1pk, gsi1sk          colección por dueño (unidades, choferes, rutas, turnos abiertos, posiciones)
  gsi2pk, gsi2sk          cobros por pasajero (historial)
  gsi3pk, gsi3sk          particiones únicas globales: rutas públicas, unidades en vivo, dueños por verificar
  ttl                     expiración automática (DynamoDB TTL)
"""
from __future__ import annotations

from decimal import Decimal

import boto3
from boto3.dynamodb.types import Binary, TypeDeserializer, TypeSerializer
from botocore.config import Config as BotoConfig
from botocore.exceptions import ClientError

_SER = TypeSerializer()
_DES = TypeDeserializer()

INDEX_KEYS = {None: ("pk", "sk"), "gsi1": ("gsi1pk", "gsi1sk"), "gsi2": ("gsi2pk", "gsi2sk"), "gsi3": ("gsi3pk", "gsi3sk")}


class ConditionFailed(Exception):
    """Falló la ConditionExpression de una escritura."""


class TxCanceled(Exception):
    """Una transacción se canceló; `reasons[i]` es el código del i-ésimo ítem (p. ej. 'ConditionalCheckFailed')."""

    def __init__(self, reasons: list[str]):
        super().__init__(f"transacción cancelada: {reasons}")
        self.reasons = reasons

    def failed(self, i: int) -> bool:
        return i < len(self.reasons) and self.reasons[i] == "ConditionalCheckFailed"


def _prep(v):
    if isinstance(v, float):
        return Decimal(repr(v))
    if isinstance(v, dict):
        return {k: _prep(x) for k, x in v.items() if x is not None}
    if isinstance(v, (list, tuple)):
        return [_prep(x) for x in v]
    return v


def to_av(value):
    return _SER.serialize(_prep(value))


def _item_to_av(item: dict) -> dict:
    return {k: to_av(v) for k, v in item.items() if v is not None}


def _plain(v):
    if isinstance(v, Decimal):
        return int(v) if v == v.to_integral_value() else float(v)
    if isinstance(v, Binary):
        return v.value
    if isinstance(v, dict):
        return {k: _plain(x) for k, x in v.items()}
    if isinstance(v, (list, tuple)):
        return [_plain(x) for x in v]
    return v


def from_item(av_item: dict | None) -> dict | None:
    if av_item is None:
        return None
    return {k: _plain(_DES.deserialize(v)) for k, v in av_item.items()}


def _values(values: dict | None) -> dict | None:
    return {k: to_av(v) for k, v in values.items()} if values else None


def _expr_kwargs(condition=None, names=None, values=None) -> dict:
    kw = {}
    if condition:
        kw["ConditionExpression"] = condition
    if names:
        kw["ExpressionAttributeNames"] = names
    if values:
        kw["ExpressionAttributeValues"] = _values(values)
    return kw


def _code(err: ClientError) -> str:
    return err.response.get("Error", {}).get("Code", "")


class Table:
    def __init__(self, name: str, client=None):
        self.name = name
        self.c = client or boto3.client("dynamodb", config=BotoConfig(retries={"max_attempts": 5, "mode": "standard"}))

    # --- lecturas ---------------------------------------------------------------------------------------------
    def get(self, pk: str, sk: str, consistent: bool = True) -> dict | None:
        r = self.c.get_item(TableName=self.name, Key={"pk": {"S": pk}, "sk": {"S": sk}}, ConsistentRead=consistent)
        return from_item(r.get("Item"))

    def batch_get(self, keys: list[tuple[str, str]], consistent: bool = True) -> dict[tuple[str, str], dict]:
        """BatchGetItem con reintento de claves no procesadas. Devuelve {(pk, sk): ítem}."""
        out: dict[tuple[str, str], dict] = {}
        uniq = list(dict.fromkeys(keys))
        for i in range(0, len(uniq), 100):
            pending = {"Keys": [{"pk": {"S": p}, "sk": {"S": s}} for p, s in uniq[i : i + 100]], "ConsistentRead": consistent}
            for _ in range(6):
                r = self.c.batch_get_item(RequestItems={self.name: pending})
                for av in r["Responses"].get(self.name, []):
                    it = from_item(av)
                    out[(it["pk"], it["sk"])] = it
                pending = r.get("UnprocessedKeys", {}).get(self.name)
                if not pending:
                    break
        return out

    def query(self, pk: str, *, sk: tuple | None = None, index: str | None = None, forward: bool = True,
              limit: int | None = None, consistent: bool | None = None, filter_expr: str | None = None,
              names: dict | None = None, values: dict | None = None, count_only: bool = False):
        """`sk`: ('begins', p) | ('between', a, b) | ('gte', a) | ('gt', a) | ('lte', a) | ('lt', a).
        Sigue la paginación hasta juntar `limit` ítems (o todos). Con `count_only` devuelve solo el conteo."""
        pk_attr, sk_attr = INDEX_KEYS[index]
        names = {"#pk": pk_attr, **(names or {})}
        vals = {":pk": pk, **(values or {})}
        cond = "#pk = :pk"
        if sk:
            names["#sk"] = sk_attr
            op = sk[0]
            if op == "begins":
                cond += " AND begins_with(#sk, :s1)"
                vals[":s1"] = sk[1]
            elif op == "between":
                cond += " AND #sk BETWEEN :s1 AND :s2"
                vals[":s1"], vals[":s2"] = sk[1], sk[2]
            else:
                cond += f" AND #sk {({'gte': '>=', 'gt': '>', 'lte': '<=', 'lt': '<'})[op]} :s1"
                vals[":s1"] = sk[1]
        kw = dict(TableName=self.name, KeyConditionExpression=cond, ExpressionAttributeNames=names,
                  ExpressionAttributeValues=_values(vals), ScanIndexForward=forward)
        if index:
            kw["IndexName"] = index
        if consistent is not None and not index:
            kw["ConsistentRead"] = consistent
        if filter_expr:
            kw["FilterExpression"] = filter_expr
        if count_only:
            kw["Select"] = "COUNT"
        items: list[dict] = []
        total = 0
        while True:
            if limit is not None and not filter_expr and not count_only:
                kw["Limit"] = limit - len(items)
            r = self.c.query(**kw)
            if count_only:
                total += r["Count"]
            else:
                items.extend(from_item(i) for i in r.get("Items", []))
            lek = r.get("LastEvaluatedKey")
            if not lek or (limit is not None and len(items) >= limit):
                break
            kw["ExclusiveStartKey"] = lek
        if count_only:
            return total
        return items[:limit] if limit is not None else items

    # --- escrituras simples -----------------------------------------------------------------------------------
    def put(self, item: dict, condition=None, names=None, values=None) -> None:
        try:
            self.c.put_item(TableName=self.name, Item=_item_to_av(item), **_expr_kwargs(condition, names, values))
        except ClientError as e:
            if _code(e) == "ConditionalCheckFailedException":
                raise ConditionFailed from e
            raise

    def update(self, pk: str, sk: str, expr: str, *, condition=None, names=None, values=None) -> dict | None:
        """UpdateItem; devuelve el ítem completo ya actualizado. Lanza ConditionFailed si no se cumple la condición."""
        try:
            r = self.c.update_item(TableName=self.name, Key={"pk": {"S": pk}, "sk": {"S": sk}}, UpdateExpression=expr,
                                   ReturnValues="ALL_NEW", **_expr_kwargs(condition, names, values))
        except ClientError as e:
            if _code(e) == "ConditionalCheckFailedException":
                raise ConditionFailed from e
            raise
        return from_item(r.get("Attributes"))

    def delete(self, pk: str, sk: str, condition=None, names=None, values=None) -> None:
        try:
            self.c.delete_item(TableName=self.name, Key={"pk": {"S": pk}, "sk": {"S": sk}}, **_expr_kwargs(condition, names, values))
        except ClientError as e:
            if _code(e) == "ConditionalCheckFailedException":
                raise ConditionFailed from e
            raise

    def next_id(self, name: str) -> int:
        """Contador atómico: IDs enteros consecutivos (la app móvil los usa como números)."""
        r = self.c.update_item(TableName=self.name, Key={"pk": {"S": f"CNT#{name}"}, "sk": {"S": "CNT"}},
                               UpdateExpression="ADD n :one", ExpressionAttributeValues={":one": {"N": "1"}}, ReturnValues="UPDATED_NEW")
        return int(r["Attributes"]["n"]["N"])

    # --- transacciones ----------------------------------------------------------------------------------------
    def op_put(self, item: dict, condition=None, names=None, values=None) -> dict:
        return {"Put": {"TableName": self.name, "Item": _item_to_av(item), **_expr_kwargs(condition, names, values)}}

    def op_update(self, pk: str, sk: str, expr: str, condition=None, names=None, values=None) -> dict:
        return {"Update": {"TableName": self.name, "Key": {"pk": {"S": pk}, "sk": {"S": sk}}, "UpdateExpression": expr,
                           **_expr_kwargs(condition, names, values)}}

    def op_delete(self, pk: str, sk: str, condition=None, names=None, values=None) -> dict:
        return {"Delete": {"TableName": self.name, "Key": {"pk": {"S": pk}, "sk": {"S": sk}}, **_expr_kwargs(condition, names, values)}}

    def transact(self, ops: list[dict]) -> None:
        try:
            self.c.transact_write_items(TransactItems=ops)
        except ClientError as e:
            if _code(e) == "TransactionCanceledException":
                reasons = [r.get("Code", "None") for r in e.response.get("CancellationReasons", [])]
                raise TxCanceled(reasons) from e
            raise


def build_update(set_: dict | None = None, add: dict | None = None, remove: list[str] | None = None):
    """Arma (expresión, nombres, valores) de un UpdateItem. Todo se aliasa: `name`, `active`, `status`… son palabras
    reservadas de DynamoDB. Un valor None en `set_` se interpreta como quitar el atributo."""
    names, values, sets, rms, adds = {}, {}, [], list(remove or []), []
    for i, (k, v) in enumerate((set_ or {}).items()):
        if v is None:
            rms.append(k)
            continue
        names[f"#s{i}"], values[f":s{i}"] = k, v
        sets.append(f"#s{i} = :s{i}")
    for i, (k, v) in enumerate((add or {}).items()):
        names[f"#a{i}"], values[f":a{i}"] = k, v
        adds.append(f"#a{i} :a{i}")
    rm_parts = []
    for i, k in enumerate(rms):
        names[f"#r{i}"] = k
        rm_parts.append(f"#r{i}")
    expr = " ".join(p for p in (
        ("SET " + ", ".join(sets)) if sets else "",
        ("REMOVE " + ", ".join(rm_parts)) if rm_parts else "",
        ("ADD " + ", ".join(adds)) if adds else "",
    ) if p)
    return expr, names, values
