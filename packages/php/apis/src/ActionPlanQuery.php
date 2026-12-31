<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Filter and paging options for {@see Transferegov::listActionPlans()} (DEC-666). */
final readonly class ActionPlanQuery
{
    public function __construct(
        public ?int $year = null,
        public ?string $beneficiaryCnpj = null,
        public ?int $page = null,
    ) {}
}
