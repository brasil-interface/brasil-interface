//! CLI smoke tests for `brasili sped check-structure`.

use std::error::Error;
use std::process::Command;

type TestResult = Result<(), Box<dyn Error>>;

#[test]
fn sped_check_structure_cli() -> TestResult {
    let valid = "|0000|018|0|01062026|30062026|EMPRESA|\n|9900|0000|1|\n|9900|9900|4|\n|9900|9990|1|\n|9900|9999|1|\n|9990|6|\n|9999|7|\n";
    let ok = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["sped", "check-structure", "--json", valid])
        .output()?;
    assert_eq!(ok.status.code(), Some(0));

    let invalid = "|0000|018|0|30062026|01062026|EMPRESA|\n|9999|9|\n";
    let bad = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["sped", "check-structure", "--json", invalid])
        .output()?;
    assert_eq!(bad.status.code(), Some(0));

    let err = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["sped", "check-structure", "--json", ""])
        .output()?;
    assert_eq!(err.status.code(), Some(1));
    Ok(())
}
