-- Fixture: a "pure" module that uses a forbidden global (os) while loading.
-- The static check only looks for vim; the isolated environment catches this.
local home = os.getenv('HOME')

return { home = home }
