export type CryptoErrorKind = "invalid_input" | "invalid_argument";

export class BrasilInterfaceCryptoError extends Error {
	readonly kind: CryptoErrorKind;
	readonly fn: string;
	readonly rule: string;
	readonly field: string | undefined;

	constructor(kind: CryptoErrorKind, fn: string, message: string, rule: string, field?: string) {
		super(message);
		this.name = "BrasilInterfaceCryptoError";
		this.kind = kind;
		this.fn = fn;
		this.rule = rule;
		this.field = field;
	}
}
