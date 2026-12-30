//! An invented person for tests, the same for the same seed (`testPerson.R1`-`testPerson.R11`).
//! **Test data only**: the CPF, the phone and the name can match those of a real person.
//!
//! ```
//! use brasil_interface::test_person;
//! let person = test_person::from_seed(1).unwrap();
//! assert_eq!(person.name, "Fernanda Santos Vieira");
//! ```

use crate::Error;
use crate::check::{digits, text};
use crate::cpf::{dv1, dv2};
use crate::error::invalid_input;
use crate::generated_data::{TEST_PERSON_NAMES, TEST_PERSON_PLACES};

const FN: &str = "testPerson.fromSeed";
/// The modulus of the generator (`testPerson.R2`), a prime.
const MODULUS: u64 = 2_147_483_647;
const MAX_SEED: u64 = 2_147_483_646;

/// What [`from_seed`] returns. Every field is invented.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FakePerson {
    /// First name and two surnames, without accents.
    pub name: String,
    /// `"F"` or `"M"`.
    pub sex: String,
    /// An ISO date, from 1950 to 2004.
    pub birth_date: String,
    /// A female first name and the surname of `name`.
    pub mother_name: String,
    /// 11 digits with the right check digits, of the fiscal region of `uf`.
    pub cpf: String,
    /// An address at the reserved domain `example.com`.
    pub email: String,
    /// A mobile: 11 digits, with the area code of `city`.
    pub phone: String,
    /// Always `Rua de Teste`.
    pub street: String,
    /// A number from 1 to 9999, as text.
    pub number: String,
    /// Always `Bairro de Teste`.
    pub neighborhood: String,
    /// The capital of `uf`.
    pub city: String,
    /// The IBGE code of `city`.
    pub municipality_code: String,
    /// The UF.
    pub uf: String,
    /// 8 digits, in a range of `uf`. It may not exist.
    pub cep: String,
}

/// The draws of a seed (`testPerson.R2`). Each draw takes one step of the generator.
struct Draws {
    state: u64,
}

impl Draws {
    /// The generator from `state`, with two steps thrown away before the first draw.
    fn new(state: u64) -> Self {
        let mut draws = Self { state };
        draws.draw(1);
        draws.draw(1);
        draws
    }

    /// The next whole number from 0 to `n - 1`.
    fn draw(&mut self, n: usize) -> usize {
        self.state = self.state * 48_271 % MODULUS;
        usize::try_from(self.state % n as u64).unwrap_or_default()
    }
}

/// The names of one table of `testPerson.R3`: `female`, `male` or `family`.
fn table(key: &str) -> &'static [&'static str] {
    TEST_PERSON_NAMES
        .iter()
        .find(|(name, _)| *name == key)
        .map(|(_, names)| *names)
        .unwrap_or_default()
}

/// Item `i` of a table. The callers draw `i` below the length of the table.
fn pick(list: &[&'static str], i: usize) -> &'static str {
    list.get(i).copied().unwrap_or_default()
}

/// Creates an invented person for tests, whose fields fit each other.
///
/// **Test data only**: the CPF, the phone and the name can match those of a real person. The same `seed`,
/// a whole number from 1 to 2147483646, gives the same person in every language of the library.
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for any other seed (`testPerson.R1`).
pub fn from_seed(seed: i64) -> Result<FakePerson, Error> {
    let state = u64::try_from(seed)
        .ok()
        .filter(|state| (1..=MAX_SEED).contains(state));
    let state = state.ok_or_else(|| invalid_input(FN, "testPerson.R1"))?;
    let mut draws = Draws::new(state);
    let female = table("female");
    let male = table("male");
    let family = table("family");
    // The order of the draws is part of the contract (testPerson.R2): one statement each.
    let (sex, given) = if draws.draw(2) == 0 {
        ("F", female)
    } else {
        ("M", male)
    };
    let first = pick(given, draws.draw(given.len()));
    let i = draws.draw(family.len());
    let offset = draws.draw(family.len() - 1);
    let last = pick(family, (i + 1 + offset) % family.len());
    let surname = pick(family, i);
    let mother_first = pick(female, draws.draw(female.len()));
    let year = 1950 + draws.draw(55);
    let month = 1 + draws.draw(12);
    let day = 1 + draws.draw(28);

    let place = TEST_PERSON_PLACES.get(draws.draw(TEST_PERSON_PLACES.len()));
    let uf = place.map_or("", |p| p.uf);
    let city = place.map_or("", |p| p.city);
    let municipality_code = place.map_or("", |p| p.municipality_code);
    let ddd = place.map_or("", |p| p.ddd);
    let cep_start = place.map_or("", |p| p.cep_start);
    let cep_end = place.map_or("", |p| p.cep_end);
    let cpf_region = place.map_or("", |p| p.cpf_region);

    let region: usize = cpf_region.parse().unwrap_or_default();
    let first_digit = draws.draw(9);
    let start = first_digit + usize::from(first_digit >= region);
    let mut cpf = digits(&format!("{start}{:07}{cpf_region}", draws.draw(10_000_000)));
    cpf.push(dv1(&cpf, &mut ()));
    cpf.push(dv2(&cpf, &mut ()));

    let phone = format!("{ddd}9{:08}", draws.draw(100_000_000));
    let low: usize = cep_start.parse().unwrap_or_default();
    let high: usize = cep_end.parse().unwrap_or_default();
    let cep = format!("{:08}", low + draws.draw(high - low + 1));
    let number = 1 + draws.draw(9999);

    Ok(FakePerson {
        name: format!("{first} {surname} {last}"),
        sex: sex.to_owned(),
        birth_date: format!("{year}-{month:02}-{day:02}"),
        mother_name: format!("{mother_first} {surname}"),
        cpf: text(&cpf),
        email: format!("{first}.{last}.{state}@example.com").to_ascii_lowercase(),
        phone,
        street: "Rua de Teste".to_owned(),
        number: number.to_string(),
        neighborhood: "Bairro de Teste".to_owned(),
        city: city.to_owned(),
        municipality_code: municipality_code.to_owned(),
        uf: uf.to_owned(),
        cep,
    })
}

#[cfg(test)]
mod tests;
