// Rules every domain shares: the address of a request, the status of a reply, and the type of each field it reads.
import { afterEach, describe, expect, it, vi } from "vitest";
import * as apis from "../src/index.js";
import { answer, MESSAGE, outcome, recording } from "./calls.js";

type Path = readonly (string | number)[];

interface Call {
  /** The fixture of the spec that holds a good reply, as `<domain>/<name>`. */
  readonly fixture: string;
  readonly run: () => Promise<unknown>;
  /** The rule a 404 names, or null when the function returns none on 404. */
  readonly notFound: string | null;
  /** Where the objects the function reads are in the reply. The first one holds the fields below. */
  readonly objects: readonly [Path, ...Path[]];
  readonly lists?: readonly Path[];
  readonly texts: string;
  readonly nullable?: string;
  readonly counts?: string;
  readonly decimals?: string;
}

const RREO = "instituicao uf anexo rotulo coluna cod_conta conta";
const SENATOR = {
  texts: "CodigoParlamentar NomeParlamentar NomeCompletoParlamentar SexoParlamentar UfParlamentar",
  nullable: "SiglaPartidoParlamentar UrlFotoParlamentar UrlPaginaParlamentar EmailParlamentar",
};
const DATASET = { texts: "id name title" };
const HOLDER = "IdentificacaoParlamentar";
const DAY = { startDate: "2026-12-01", endDate: "2026-12-02" };

const CALLS: Record<string, Call> = {
  ["aneel.listTariffFlags"]: {
    fixture: "aneel/flags-page-1",
    run: () => apis.aneel.listTariffFlags(),
    notFound: "aneel.R7",
    objects: [["result", "records", 0], ["result"]],
    lists: [["result", "records"]],
    texts: "DatGeracaoConjuntoDados DatCompetencia NomBandeiraAcionada VlrAdicionalBandeira",
    counts: "_id",
  },
  ["aneel.searchDatasets"]: {
    fixture: "aneel/datasets-page-1",
    run: () => apis.aneel.searchDatasets({ query: "energia" }),
    notFound: "aneel.R7",
    objects: [["result", "results", 0], ["result"]],
    lists: [["result", "results"]],
    ...DATASET,
    nullable: "notes organization metadata_modified license_title",
    counts: "num_resources",
  },
  ["bcbRates.listDailyPeriods"]: {
    fixture: "bcbRates/daily-periods",
    run: () => apis.bcbRates.listDailyPeriods(),
    notFound: "bcbRates.R6",
    objects: [["value", 0]],
    lists: [["value"]],
    texts: "inicioPeriodo fimPeriodo",
  },
  ["bcbRates.listDailyRates"]: {
    fixture: "bcbRates/daily-period",
    run: () => apis.bcbRates.listDailyRates({ startDate: "2026-12-01" }),
    notFound: "bcbRates.R6",
    objects: [["value", 0]],
    lists: [["value"]],
    texts: "InicioPeriodo FimPeriodo Segmento Modalidade InstituicaoFinanceira cnpj8",
    counts: "Posicao",
    decimals: "TaxaJurosAoMes TaxaJurosAoAno",
  },
  ["bcbRates.listHomeLoanRates"]: {
    fixture: "bcbRates/rates-month",
    run: () => apis.bcbRates.listHomeLoanRates({ yearMonth: "2026-10" }),
    notFound: "bcbRates.R6",
    objects: [["value", 0]],
    lists: [["value"]],
    texts: "anoMes Mes Modalidade InstituicaoFinanceira cnpj8",
    counts: "Posicao",
    decimals: "TaxaJurosAoMes TaxaJurosAoAno",
  },
  ["bndes.getDataset"]: {
    fixture: "bndes/dataset-show",
    run: () => apis.bndes.getDataset("exemplo-infraestrutura-sintetica"),
    notFound: null,
    objects: [["result"], ["result", "tags", 0], ["result", "resources", 0]],
    lists: [
      ["result", "tags"],
      ["result", "resources"],
    ],
    ...DATASET,
    nullable: "notes url organization license_title metadata_modified",
  },
  ["bndes.searchDatasets"]: {
    fixture: "bndes/search-page-1",
    run: () => apis.bndes.searchDatasets({ query: "infraestrutura" }),
    notFound: "C-ERR-2",
    objects: [["result", "results", 0], ["result"]],
    lists: [["result", "results"]],
    ...DATASET,
    nullable: "notes url organization metadata_modified",
    counts: "num_resources",
  },
  ["camara.getBill"]: {
    fixture: "camara/bill-2196833",
    run: () => apis.camara.getBill(2_196_833),
    notFound: null,
    objects: [["dados"]],
    texts: "siglaTipo ementa",
    nullable:
      "dataApresentacao descricaoTipo ementaDetalhada keywords statusProposicao urlInteiroTeor",
    counts: "id codTipo numero ano",
  },
  ["camara.getDeputy"]: {
    fixture: "camara/deputy-220538",
    run: () => apis.camara.getDeputy(220_538),
    notFound: null,
    objects: [["dados"], ["dados", "ultimoStatus"]],
    texts: "nomeCivil",
    nullable: "escolaridade ufNascimento municipioNascimento urlWebsite",
    counts: "id",
  },
  ["camara.listBills"]: {
    fixture: "camara/bills-pec-2023",
    run: () => apis.camara.listBills("PEC", 2023),
    notFound: "camara.R8",
    objects: [
      ["dados", 0],
      ["links", 0],
    ],
    lists: [["dados"], ["links"]],
    texts: "siglaTipo ementa",
    nullable: "dataApresentacao",
    counts: "id codTipo numero ano",
  },
  ["camara.listDeputies"]: {
    fixture: "camara/deputies-rr",
    run: () => apis.camara.listDeputies("RR"),
    notFound: "camara.R8",
    objects: [["dados", 0]],
    lists: [["dados"]],
    texts: "nome siglaPartido siglaUf",
    nullable: "urlFoto email",
    counts: "id idLegislatura",
  },
  ["ibgeSidra.query"]: {
    fixture: "ibgeSidra/sidra-1612-milho-2023",
    run: () =>
      apis.ibgeSidra.query({
        table: "1612",
        territoryLevel: "1",
        territory: "all",
        variable: "214",
        period: "2023",
        classifications: [{ id: "81", categories: "2711" }],
      }),
    notFound: "C-ERR-2",
    objects: [[1], [0]],
    texts: "NC NN V D1C D1N D2C D2N D3C D3N D4C D4N",
    nullable: "MC MN",
  },
  ["ipeadata.getMetadata"]: {
    fixture: "ipeadata/meta-ipca",
    run: () => apis.ipeadata.getMetadata("PRECOS12_IPCA12"),
    notFound: "ipeadata.R6",
    objects: [["value", 0]],
    lists: [["value"]],
    texts: "SERCODIGO",
    nullable:
      "SERNOME SERCOMENTARIO SERATUALIZACAO BASNOME FNTSIGLA FNTNOME FNTURL PERNOME UNINOME MULNOME SERSTATUS PAICODIGO",
  },
  ["ipeadata.getValues"]: {
    fixture: "ipeadata/valores-ipca-recorte",
    run: () => apis.ipeadata.getValues("PRECOS12_IPCA12"),
    notFound: "ipeadata.R6",
    objects: [["value", 0]],
    lists: [["value"]],
    texts: "SERCODIGO VALDATA NIVNOME TERCODIGO",
  },
  ["pncp.getOrgan"]: {
    fixture: "pncp/organ-found",
    run: () => apis.pncp.getOrgan("11.222.333/0001-81"),
    notFound: null,
    objects: [[]],
    texts: "cnpj razaoSocial",
    nullable:
      "nomeFantasia codigoNaturezaJuridica descricaoNaturezaJuridica esferaId poderId situacaoCadastral",
  },
  ["pncp.listTenders"]: {
    fixture: "pncp/tenders-page1",
    run: () => apis.pncp.listTenders({ ...DAY, modality: 6 }),
    notFound: "pncp.R7",
    objects: [
      ["data", 0],
      ["data", 0, "orgaoEntidade"],
      ["data", 0, "unidadeOrgao"],
    ],
    lists: [["data"]],
    texts:
      "numeroControlePNCP numeroCompra modalidadeNome situacaoCompraNome objetoCompra dataPublicacaoPncp",
    nullable: "processo",
    counts: "anoCompra modalidadeId",
    decimals: "valorTotalEstimado",
  },
  ["senado.getMatter"]: {
    fixture: "senado/materia-160000",
    run: () => apis.senado.getMatter(160_000),
    notFound: "senado.R8",
    objects: [[0]],
    texts: "identificacao tramitando",
    nullable: "tipoDocumento ementa autoria dataApresentacao situacaoAtual urlDocumento",
    counts: "id codigoMateria",
  },
  ["senado.getSenator"]: {
    fixture: "senado/senador-5672",
    run: () => apis.senado.getSenator(5672),
    notFound: "senado.R8",
    objects: [["DetalheParlamentar", "Parlamentar", HOLDER], ["DetalheParlamentar"]],
    ...SENATOR,
  },
  ["senado.listSenators"]: {
    fixture: "senado/senadores-atual-recorte",
    run: () => apis.senado.listSenators(),
    notFound: "senado.R8",
    objects: [
      ["ListaParlamentarEmExercicio", "Parlamentares", "Parlamentar", 0, HOLDER],
      ["ListaParlamentarEmExercicio", "Parlamentares", "Parlamentar", 0],
      ["ListaParlamentarEmExercicio", "Parlamentares"],
      ["ListaParlamentarEmExercicio"],
    ],
    lists: [["ListaParlamentarEmExercicio", "Parlamentares", "Parlamentar"]],
    ...SENATOR,
  },
  ["siconfi.getDca"]: {
    fixture: "siconfi/dca-sp-2023",
    run: () => apis.siconfi.getDca({ year: 2023, entityCode: 3_550_308 }),
    notFound: "siconfi.R9",
    objects: [["items", 0]],
    lists: [["items"]],
    texts: RREO,
    counts: "exercicio cod_ibge populacao",
    decimals: "valor",
  },
  ["siconfi.getRgf"]: {
    fixture: "siconfi/rgf-sp-2024-q1-e",
    run: () => apis.siconfi.getRgf({ year: 2024, period: 1, entityCode: 3_550_308, power: "E" }),
    notFound: "siconfi.R9",
    objects: [["items", 0]],
    lists: [["items"]],
    texts: `${RREO} periodicidade co_poder esfera`,
    counts: "exercicio periodo cod_ibge populacao",
    decimals: "valor",
  },
  ["siconfi.getRreo"]: {
    fixture: "siconfi/rreo-sp-2024-b1",
    run: () => apis.siconfi.getRreo({ year: 2024, period: 1, entityCode: 3_550_308 }),
    notFound: "siconfi.R9",
    objects: [["items", 0]],
    lists: [["items"]],
    texts: `${RREO} demonstrativo periodicidade esfera`,
    counts: "exercicio periodo cod_ibge populacao",
    decimals: "valor",
  },
  ["siconfi.listEntities"]: {
    fixture: "siconfi/entes-recorte",
    run: () => apis.siconfi.listEntities(),
    notFound: "siconfi.R9",
    objects: [["items", 0]],
    lists: [["items"]],
    texts: "ente capital regiao esfera cnpj",
    nullable: "uf",
    counts: "cod_ibge exercicio populacao",
  },
  ["tceSp.listMunicipalities"]: {
    fixture: "tceSp/municipios-sintetico",
    run: () => apis.tceSp.listMunicipalities(),
    notFound: "C-ERR-2",
    objects: [[0]],
    texts: "municipio municipio_extenso",
  },
  ["tceSp.listRevenues"]: {
    fixture: "tceSp/receitas-sintetico",
    run: () => apis.tceSp.listRevenues({ municipality: "municipio-alfa", year: 2024, month: 1 }),
    notFound: "C-ERR-2",
    objects: [[0]],
    texts: "orgao mes ds_fonte_recurso ds_cd_aplicacao_fixo ds_alinea ds_subalinea vl_arrecadacao",
  },
  ["tcu.listDebarredCompanies"]: {
    fixture: "tcu/inidoneos-pj-sintetico",
    run: () => apis.tcu.listDebarredCompanies(),
    notFound: "tcu.R8",
    objects: [[0]],
    texts:
      "numeroProcessoFormatado nome tipoRegistro numeroAcordaoFormatado dataAcordao dataTransitoEmJulgado dataFinalSancao linkDeliberacoesProcesso linkAcompanhamentoProcesso",
    nullable: "numeroRegistro municipio uf",
  },
  ["tcu.listRulings"]: {
    fixture: "tcu/acordaos-recorte",
    run: () => apis.tcu.listRulings(0, 1),
    notFound: "tcu.R5",
    objects: [[0]],
    texts: "key tipo anoAcordao titulo numeroAcordao colegiado dataSessao relator situacao",
    nullable: "numeroAta sumario urlArquivo urlArquivoPdf urlAcordao",
  },
  ["transferegov.listActionPlans"]: {
    fixture: "transferegov/planos-acao-pagina",
    run: () => apis.transferegov.listActionPlans({}),
    notFound: "transferegov.R6",
    objects: [[0]],
    texts:
      "codigo_plano_acao modalidade_plano_acao situacao_plano_acao cnpj_beneficiario_plano_acao nome_beneficiario_plano_acao uf_beneficiario_plano_acao nome_parlamentar_emenda_plano_acao ano_emenda_parlamentar_plano_acao codigo_parlamentar_emenda_plano_acao numero_emenda_parlamentar_plano_acao codigo_emenda_parlamentar_formatado_plano_acao",
    nullable:
      "codigo_descricao_areas_politicas_publicas_plano_acao descricao_programacao_orcamentaria_plano_acao motivo_impedimento_plano_acao",
    counts: "id_plano_acao ano_plano_acao sequencial_emenda_parlamentar_plano_acao id_programa",
    decimals: "valor_custeio_plano_acao valor_investimento_plano_acao",
  },
};

const LARGEST = "9007199254740991";
/** JSON texts of the wrong type. */
const NOT_TEXT = ["5", "1.5", "true", "{}", "[]", '["text"]'];
const NOT_OBJECT = ["5", '"text"', "true", "[]"];
const NOT_LIST = ["null", "5", '"text"', "true", "{}"];
const NOT_NUMBER = ['"1"', "true", "{}", "[]", "[1]"];
const NOT_COUNT = [...NOT_NUMBER, "null", "1.5", "-1", "-0", "9007199254740992"];

function words(names = ""): string[] {
  return names.split(" ").filter((name) => name !== "");
}

const MARK = "@value@";

/** A copy of `value` with MARK at `path`, or with nothing there when `drop` is true. */
function marked(value: unknown, [key, ...rest]: Path, drop: boolean): unknown {
  if (key === undefined) {
    return MARK;
  }
  const copy = structuredClone(value) as Record<string | number, unknown>;
  copy[key] = drop && rest.length === 0 ? undefined : marked(copy[key], rest, drop);
  return copy;
}

/** The good reply of a call, as JSON, with the value at `path` written as `json`, or taken out. */
function replyWith(call: Call, path: Path, json?: string): string {
  const [domain = "", name = ""] = call.fixture.split("/");
  const body = marked(recording(domain, name).body, path, json === undefined);
  return JSON.stringify(body).replace(`"${MARK}"`, () => json ?? "");
}

/** What a call gives for its good reply with one value changed, or taken out. */
function given(call: Call, path: Path, json?: string): Promise<unknown> {
  answer(replyWith(call, path, json));
  return outcome(call.run);
}

const TABLE = Object.entries(CALLS);

afterEach(() => {
  vi.restoreAllMocks();
});

describe.each(TABLE)("%s", (fn, call) => {
  const [domain = "", name = ""] = call.fixture.split("/");
  const recorded = recording(domain, name);
  const good = JSON.stringify(recorded.body);
  const upstream = { kind: "upstream", function: fn };
  function fields(names?: string): Path[] {
    return words(names).map((field) => [...call.objects[0], field]);
  }

  it("sends the recorded request to the official address when no baseUrl is given", async () => {
    const urls = answer(good);
    expect(await outcome(call.run)).toHaveProperty("returned");
    expect(urls()).toEqual([recorded.url]);
  });

  it("reads a reply of status 299, and refuses one of status 300 (C-ERR-2)", async () => {
    answer(good);
    const expected = await outcome(call.run);
    answer(good, 299);
    expect(await outcome(call.run)).toEqual(expected);
    answer(good, 300);
    expect(await outcome(call.run)).toMatchObject({ ...upstream, rule: "C-ERR-2" });
  });

  it("gives the 404 its rule, or none when the function looks one thing up", async () => {
    answer("{}", 404);
    expect(await outcome(call.run)).toMatchObject(
      call.notFound === null
        ? { returned: null }
        : {
            kind: "not_found",
            function: fn,
            rule: call.notFound,
            message: expect.stringMatching(MESSAGE) as unknown,
          },
    );
  });

  it("refuses a body that is not JSON, or whose objects and lists are another type", async () => {
    const body = Array.isArray(recorded.body) ? NOT_LIST : ["null", ...NOT_OBJECT];
    for (const text of ["", "<html>", ...body]) {
      answer(text);
      expect(await outcome(call.run), text).toMatchObject(upstream);
    }
    for (const path of call.objects.filter((at) => at.length > 0)) {
      for (const json of ["null", ...NOT_OBJECT]) {
        expect(await given(call, path, json), `${path} ${json}`).toMatchObject(upstream);
      }
    }
    for (const path of call.lists ?? []) {
      for (const json of [undefined, ...NOT_LIST]) {
        expect(await given(call, path, json), `${path} ${json}`).toMatchObject(upstream);
      }
    }
  });

  it("refuses a missing field and one of the wrong type, and takes null only where it may be", async () => {
    const wrong: [Path[], (string | undefined)[]][] = [
      [fields(call.texts), [undefined, "null", ...NOT_TEXT]],
      [fields(call.nullable), NOT_TEXT],
      [fields(call.counts), [undefined, ...NOT_COUNT]],
      [fields(call.decimals), [...NOT_NUMBER, "1e5"]],
    ];
    for (const [paths, values] of wrong) {
      for (const path of paths) {
        for (const json of values) {
          expect(await given(call, path, json), `${path} ${json}`).toMatchObject(upstream);
        }
      }
    }
    for (const path of fields(call.nullable)) {
      expect(await given(call, path, "null"), `${path}`).toHaveProperty("returned");
    }
  });

  it("keeps the digits of a count up to 2^53 - 1", async () => {
    for (const path of fields(call.counts)) {
      expect(JSON.stringify(await given(call, path, LARGEST)), `${path}`).toContain(LARGEST);
    }
  });
});
