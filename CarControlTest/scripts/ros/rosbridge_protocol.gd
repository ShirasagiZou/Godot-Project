class_name RosBridgeProtocol
extends RefCounted

## rosbridge v2 JSON 协议编解码（不额外添加桥接服务不认识的外层字段）


static func encode_advertise(topic: String, msg_type: String, id: String = "") -> String:
	var payload := {
		"op": "advertise",
		"topic": topic,
		"type": msg_type,
	}
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func encode_unadvertise(topic: String, id: String = "") -> String:
	var payload := {
		"op": "unadvertise",
		"topic": topic,
	}
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func encode_publish(topic: String, msg: Dictionary, id: String = "") -> String:
	var payload := {
		"op": "publish",
		"topic": topic,
		"msg": msg,
	}
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func encode_subscribe(topic: String, msg_type: String, id: String = "") -> String:
	var payload := {
		"op": "subscribe",
		"topic": topic,
		"type": msg_type,
	}
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func encode_unsubscribe(topic: String, id: String = "") -> String:
	var payload := {
		"op": "unsubscribe",
		"topic": topic,
	}
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func encode_call_service(service: String, args: Dictionary = {}, id: String = "", service_type: String = "") -> String:
	var payload := {
		"op": "call_service",
		"service": service,
	}
	if not service_type.is_empty():
		payload["type"] = service_type
	if not args.is_empty():
		payload["args"] = args
	if not id.is_empty():
		payload["id"] = id
	return JSON.stringify(payload)


static func decode_message(text: String) -> Dictionary:
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	if not d.has("op") or typeof(d["op"]) != TYPE_STRING:
		return {}
	return d
