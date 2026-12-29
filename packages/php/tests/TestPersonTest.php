<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\Cep;
use BrasilInterface\Cpf;
use BrasilInterface\ErrorKind;
use BrasilInterface\Municipality;
use BrasilInterface\Phone;
use BrasilInterface\TestPerson;
use PHPUnit\Framework\TestCase;

final class TestPersonTest extends TestCase
{
    public function testGivesTheSamePersonForTheSameSeedAndAnotherForTheNextOne(): void
    {
        self::assertEquals(TestPerson::fromSeed(1), TestPerson::fromSeed(1));
        self::assertNotEquals(TestPerson::fromSeed(1), TestPerson::fromSeed(2));
    }

    public function testGivesFieldsThatFitEachOther(): void
    {
        for ($seed = 1; $seed <= 500; $seed++) {
            $person = TestPerson::fromSeed($seed);
            self::assertTrue(Cpf::isValid($person->cpf));
            self::assertTrue(Phone::isValidMobile($person->phone));
            self::assertSame($person->uf, Cep::getState($person->cep)->uf);
            $municipality = Municipality::getByCode($person->municipalityCode);
            self::assertNotNull($municipality);
            self::assertSame($person->city, $municipality->name);
            self::assertSame($person->uf, $municipality->uf);
            self::assertSame(\explode(' ', $person->name)[1], \explode(' ', $person->motherName)[1]);
        }
    }

    public function testRefusesASeedThatIsNotAWholeNumberFromOneTo2147483646(): void
    {
        foreach ([0, 2147483647, 1.5, \NAN, '1', true, null] as $seed) {
            $this->assertRaises(ErrorKind::InvalidInput, 'testPerson.R1', fn() => TestPerson::fromSeed($seed));
        }
    }

    private function assertRaises(ErrorKind $kind, string $rule, \Closure $call): void
    {
        try {
            $call();
        } catch (BrasilInterfaceException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame($rule, $e->rule);

            return;
        }
        self::fail("no error, expected {$rule}");
    }
}
