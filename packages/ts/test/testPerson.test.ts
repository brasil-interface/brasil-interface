import { describe, expect, it } from "vitest";
import { cep, cpf, municipality, phone, testPerson } from "../src/index.js";
import { thrown } from "./helpers.js";

describe("testPerson", () => {
  it("gives the same person for the same seed, and another for the next", () => {
    expect(testPerson.fromSeed(1)).toEqual(testPerson.fromSeed(1));
    expect(testPerson.fromSeed(1)).not.toEqual(testPerson.fromSeed(2));
  });

  it("gives fields that fit each other", () => {
    for (let seed = 1; seed <= 500; seed += 1) {
      const person = testPerson.fromSeed(seed);
      expect(cpf.isValid(person.cpf)).toBe(true);
      expect(phone.isValidMobile(person.phone)).toBe(true);
      expect(cep.getState(person.cep)).toEqual({ uf: person.uf });
      expect(municipality.getByCode(person.municipalityCode)).toMatchObject({
        name: person.city,
        uf: person.uf,
      });
      expect(person.name.split(" ")[1]).toBe(person.motherName.split(" ")[1]);
    }
  });

  it("refuses a seed that is not a whole number from 1 to 2147483646", () => {
    for (const seed of [0, 2_147_483_647, 1.5, Number.NaN]) {
      expect(thrown(() => testPerson.fromSeed(seed))).toMatchObject({
        kind: "invalid_input",
        rule: "testPerson.R1",
      });
    }
  });
});
