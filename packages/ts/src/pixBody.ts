import { BrasilInterfaceError } from "./errors.js";
import { codePoints } from "./normalise.js";
import { isAbsent, isRecord } from "./options.js";

const MAX_CODE_POINTS = 1_000_000; // the cap of the body, in place of C-NORM-8
const AMOUNT = /^[0-9]{1,10}\.[0-9]{2}$/u;

/** A JSON object of the body. */
export type Node = Readonly<Record<string, unknown>>;

/** Reads the JSON body of a Pix API notification. Every wrong shape is `invalid_input`. */
export class BodyReader {
  private readonly fn: string;
  private readonly rule: string;

  constructor(fn: string, rule: string) {
    this.fn = fn;
    this.rule = rule;
  }

  bad(what: string, rule = this.rule): BrasilInterfaceError {
    const [domain] = this.fn.split(".");
    return new BrasilInterfaceError("invalid_input", this.fn, `${this.fn}: bad ${what}`, {
      rule: `${domain}.${rule}`,
    });
  }

  parse(body: unknown): Node {
    if (
      typeof body !== "string" ||
      (body.length > MAX_CODE_POINTS && codePoints(body) > MAX_CODE_POINTS)
    ) {
      throw this.bad("body");
    }
    let value: unknown;
    try {
      value = JSON.parse(body);
    } catch {
      throw this.bad("body");
    }
    return this.object(value, "body");
  }

  object(value: unknown, what: string): Node {
    if (!isRecord(value) || Array.isArray(value)) {
      throw this.bad(what);
    }
    return value as Node;
  }

  /** An object inside `node`, empty when it is absent. */
  child(node: Node, name: string): Node {
    const value = node[name];
    return isAbsent(value) ? {} : this.object(value, name);
  }

  /** The objects of a list, or undefined when the list is absent. A value that is not a list breaks `rule`. */
  list(node: Node, name: string, rule = this.rule): Node[] | undefined {
    const value = node[name];
    if (isAbsent(value)) {
      return undefined;
    }
    if (!Array.isArray(value)) {
      throw this.bad(name, rule);
    }
    return value.map((item) => this.object(item, name));
  }

  optional(node: Node, name: string): string | null {
    const value = node[name];
    if (isAbsent(value)) {
      return null;
    }
    if (typeof value !== "string" || value === "") {
      throw this.bad(name);
    }
    return value;
  }

  text(node: Node, name: string): string {
    const value = this.optional(node, name);
    if (value === null) {
      throw this.bad(name);
    }
    return value;
  }

  /** An amount in reais, as it comes, or null. */
  optionalAmount(node: Node, name: string): string | null {
    const value = this.optional(node, name);
    if (value !== null && !AMOUNT.test(value)) {
      throw this.bad(name);
    }
    return value;
  }

  amount(node: Node, name: string): string {
    this.text(node, name);
    return this.optionalAmount(node, name) as string;
  }
}
