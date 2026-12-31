# frozen_string_literal: true

# Network clients of the apis package: BCB SGS, IBGE, BrasilAPI, CEP and the gov.br login (conventions C-NET). It does not use the core gem.
require_relative "api_error"
require_relative "apis/version"
require_relative "apis/iso_date"
require_relative "apis/http"
require_relative "apis/item"
require_relative "apis/text"
require_relative "apis/wire"
require_relative "bcb_sgs"
require_relative "bcb_ptax"
require_relative "bcb_focus"
require_relative "ibge"
require_relative "ipeadata"
require_relative "brasil_api"
require_relative "cep"
require_relative "siconfi"
require_relative "govbr"
