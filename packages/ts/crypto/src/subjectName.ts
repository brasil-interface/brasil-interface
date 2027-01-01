import * as asn1js from "asn1js";
import type * as pkijs from "pkijs";

/** RFC 4514 section 3. Any other attribute is written as its dotted OID. */
const NAMES: Record<string, string> = {
	"2.5.4.3": "CN",
	"2.5.4.6": "C",
	"2.5.4.7": "L",
	"2.5.4.8": "ST",
	"2.5.4.9": "STREET",
	"2.5.4.10": "O",
	"2.5.4.11": "OU",
	"0.9.2342.19200300.100.1.1": "UID",
	"0.9.2342.19200300.100.1.25": "DC",
};

/** RFC 4514 section 2.4. */
function escapeValue(value: string): string {
	return value
		.replace(/[\\,+"<>;]|^[ #]| $/g, "\\$&")
		.replaceAll("\0", "\\00");
}

function decodeText(value: asn1js.BaseBlock): string | null {
	const isText =
		value instanceof asn1js.Utf8String ||
		value instanceof asn1js.PrintableString ||
		value instanceof asn1js.IA5String;
	if (!isText) {
		return null;
	}
	const bytes = value.valueBlock.valueHexView;
	if (!(value instanceof asn1js.Utf8String) && bytes.some((byte) => byte > 127)) {
		return null;
	}
	try {
		return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes);
	} catch {
		return null;
	}
}

function formatAttribute(attribute: asn1js.Sequence): string {
	const [type, value] = attribute.valueBlock.value;
	if (!(type instanceof asn1js.ObjectIdentifier && value)) {
		throw new Error("malformed name attribute");
	}
	const oid = type.valueBlock.toString();
	const name = NAMES[oid];
	const text = name === undefined ? null : decodeText(value);
	if (text !== null) {
		return `${name}=${escapeValue(text)}`;
	}
	return `${name ?? oid}=#${Buffer.from(value.valueBeforeDecodeView).toString("hex")}`;
}

/**
 * Formats a subject as cmsSign.R5 says. pkijs flattens multi-valued RDNs, so this reads the
 * original DER with asn1js.
 */
export function formatName(name: pkijs.RelativeDistinguishedNames): string {
	const { result } = asn1js.fromBER(name.valueBeforeDecode);
	if (!(result instanceof asn1js.Sequence)) {
		throw new Error("malformed name");
	}
	return result.valueBlock.value
		.map((rdn) =>
			(rdn as asn1js.Set).valueBlock.value
				.map((attribute) => formatAttribute(attribute as asn1js.Sequence))
				.join("+"),
		)
		.reverse()
		.join(",");
}
