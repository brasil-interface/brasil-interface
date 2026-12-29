use super::*;
use crate::{ErrorKind, cep, cpf, municipality, phone};

#[test]
fn gives_the_same_person_for_the_same_seed_and_another_for_the_next() {
    assert_eq!(from_seed(1).unwrap(), from_seed(1).unwrap());
    assert_ne!(from_seed(1).unwrap(), from_seed(2).unwrap());
}

#[test]
fn gives_fields_that_fit_each_other() {
    for seed in 1..=500 {
        let person = from_seed(seed).unwrap();
        assert!(cpf::is_valid(&person.cpf));
        assert!(phone::is_valid_mobile(&person.phone));
        assert_eq!(cep::get_state(&person.cep).unwrap().uf, person.uf);
        let municipality = municipality::get_by_code(&person.municipality_code).unwrap();
        assert_eq!(
            (municipality.name, municipality.uf),
            (person.city, person.uf)
        );
        assert_eq!(
            person.name.split(' ').nth(1),
            person.mother_name.split(' ').nth(1)
        );
    }
}

#[test]
fn refuses_a_seed_that_is_not_a_whole_number_from_1_to_2147483646() {
    for seed in [0, -1, 2_147_483_647] {
        let error = from_seed(seed).expect_err("refused");
        assert_eq!(
            (error.kind, error.rule),
            (ErrorKind::InvalidInput, "testPerson.R1")
        );
    }
    assert!(from_seed(2_147_483_646).is_ok());
}
