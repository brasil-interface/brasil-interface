<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One special transfer action plan without bank, branch or account fields (DEC-665). */
final readonly class ActionPlan
{
    public function __construct(
        public int $id,
        public string $code,
        public int $year,
        public string $modality,
        public string $status,
        public string $beneficiaryCnpj,
        public string $beneficiaryName,
        public string $beneficiaryUf,
        public string $parliamentarianName,
        public string $amendmentYear,
        public string $parliamentarianCode,
        public int $amendmentSequence,
        public string $amendmentNumber,
        public string $amendmentFormattedCode,
        public ?string $policyAreas,
        public ?string $budgetDescription,
        public ?string $impedimentReason,
        public string $currentExpenseAmount,
        public string $investmentAmount,
        public int $programId,
    ) {}
}
