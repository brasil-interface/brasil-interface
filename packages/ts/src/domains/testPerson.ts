import { mod11, weightedSum } from "../digits.js";
import { BrasilInterfaceError } from "../errors.js";
import { type TestPersonPlacesRow, testPersonNames, testPersonPlaces } from "../generated/data.js";

/** What {@link fromSeed} returns. Every field is invented. */
export interface FakePerson {
  /** First name and two surnames, without accents. */
  name: string;
  /** `"F"` or `"M"`. */
  sex: string;
  /** An ISO date, from 1950 to 2004. */
  birthDate: string;
  motherName: string;
  /** 11 digits with the right check digits, of the fiscal region of `uf`. */
  cpf: string;
  /** An address at the reserved domain `example.com`. */
  email: string;
  /** A mobile: 11 digits, with the area code of `city`. */
  phone: string;
  street: string;
  number: string;
  neighborhood: string;
  /** The capital of `uf`. */
  city: string;
  /** The IBGE code of `city`. */
  municipalityCode: string;
  uf: string;
  /** 8 digits, in a range of `uf`. It may not exist. */
  cep: string;
}

const FN = "testPerson.fromSeed";
const MODULUS = 2_147_483_647;

/** The draws of a seed (R2): each call gives the next whole number from 0 to `n - 1`. */
function drawer(seed: number): (n: number) => number {
  let state = seed;
  function draw(n: number): number {
    state = (state * 48_271) % MODULUS;
    return state % n;
  }
  draw(1);
  draw(1);
  return draw;
}

function padded(n: number, length: number): string {
  return String(n).padStart(length, "0");
}

/** The digits and the next check digit of a CPF (cpf.R3, cpf.R4). */
function withCheckDigit(digits: string): string {
  const weights = Array.from(digits, (_, i) => digits.length + 1 - i);
  return `${digits}${mod11(weightedSum(digits, weights))}`;
}

/** A CPF whose ninth digit is the fiscal region (R7). */
function cpfOf(region: string, draw: (n: number) => number): string {
  const first = draw(9);
  const start = first + (first >= Number(region) ? 1 : 0);
  return withCheckDigit(withCheckDigit(`${start}${padded(draw(10_000_000), 7)}${region}`));
}

/**
 * Creates an invented person for tests, whose fields fit each other. **Test data only**: the CPF, the phone and the
 * name can match those of a real person. The same `seed`, a whole number from 1 to 2147483646, gives the same person
 * in every language of the library.
 * Throws {@link BrasilInterfaceError} (`invalid_input`) for any other seed.
 */
export function fromSeed(seed: number): FakePerson {
  if (!Number.isInteger(seed) || seed < 1 || seed >= MODULUS) {
    throw new BrasilInterfaceError(
      "invalid_input",
      FN,
      `${FN}: seed must be a whole number from 1 to 2147483646`,
      { rule: "testPerson.R1" },
    );
  }
  const draw = drawer(seed);
  function pick(list: readonly string[]): string {
    return list[draw(list.length)] as string;
  }
  const { female, male, family } = testPersonNames;
  // The order of the draws is part of the contract (R2).
  const sex = draw(2) === 0 ? "F" : "M";
  const first = pick(sex === "F" ? female : male);
  const i = draw(family.length);
  const last = family[(i + 1 + draw(family.length - 1)) % family.length] as string;
  const motherName = `${pick(female)} ${family[i]}`;
  const birthDate = `${1950 + draw(55)}-${padded(1 + draw(12), 2)}-${padded(1 + draw(28), 2)}`;
  const place = testPersonPlaces[draw(testPersonPlaces.length)] as TestPersonPlacesRow;
  const cpf = cpfOf(place.cpfRegion, draw);
  const phone = `${place.ddd}9${padded(draw(100_000_000), 8)}`;
  const cepStart = Number(place.cepStart);
  const cep = padded(cepStart + draw(Number(place.cepEnd) - cepStart + 1), 8);
  return {
    name: `${first} ${family[i]} ${last}`,
    sex,
    birthDate,
    motherName,
    cpf,
    email: `${first}.${last}.${seed}@example.com`.toLowerCase(),
    phone,
    street: "Rua de Teste",
    number: String(1 + draw(9999)),
    neighborhood: "Bairro de Teste",
    city: place.city,
    municipalityCode: place.municipalityCode,
    uf: place.uf,
    cep,
  };
}
