<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of TestPerson::fromSeed(). Every field is invented. */
final readonly class FakePerson
{
    public function __construct(
        /** First name and two surnames, without accents. */
        public string $name,
        /** `"F"` or `"M"`. */
        public string $sex,
        /** An ISO date, from 1950 to 2004. */
        public string $birthDate,
        public string $motherName,
        /** 11 digits with the right check digits, of the fiscal region of `uf`. */
        public string $cpf,
        /** An address at the reserved domain `example.com`. */
        public string $email,
        /** A mobile: 11 digits, with the area code of `city`. */
        public string $phone,
        public string $street,
        public string $number,
        public string $neighborhood,
        /** The capital of `uf`. */
        public string $city,
        /** The IBGE code of `city`. */
        public string $municipalityCode,
        public string $uf,
        /** 8 digits, in a range of `uf`. It may not exist. */
        public string $cep,
    ) {}
}
