<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of action plans with lookahead `hasMore` (DEC-667). */
final readonly class ActionPlanPage
{
    /** @param list<ActionPlan> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
