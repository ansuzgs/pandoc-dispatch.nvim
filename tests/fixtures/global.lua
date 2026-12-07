-- Fixture: un módulo "puro" que usa una global prohibida (os) al cargarse.
-- La comprobación estática solo busca vim; esto lo caza el entorno aislado.
local home = os.getenv('HOME')

return { home = home }
