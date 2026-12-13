-- Pickers git de Telescope dont l'aperçu est un terminal qui affiche le diff avec
-- difftastic, en couleur. Les aperçus d'origine passent par `git diff` en texte brut :
-- avec `diff.external = difft` dans la config git, ils perdent toute coloration.
local builtin = require("telescope.builtin")
local previewers = require("telescope.previewers")

local M = {}

-- Affichage sur une colonne : le panneau d'aperçu est trop étroit pour le côte à côte
local difft = { "difft", "--display=inline", "--color=always" }

-- git avec difft comme outil de diff, quelle que soit la config git de l'utilisateur
local function git(args)
  local cmd = { "git", "-c", "diff.external=" .. table.concat(difft, " "), "--no-pager" }
  return vim.list_extend(cmd, args)
end

local function racine_git()
  local racine = vim.fn.systemlist({ "git", "rev-parse", "--show-toplevel" })[1]
  if vim.v.shell_error ~= 0 then
    return nil
  end
  return racine
end

local function apercu(titre, cwd, commande)
  return previewers.new_termopen_previewer({
    title = titre,
    cwd = cwd,
    get_command = commande,
  })
end

-- Commits du dépôt : message et diff de chaque commit
function M.commits(opts)
  opts = opts or {}
  opts.previewer = apercu("Commit (difftastic)", nil, function(entry)
    return git({ "show", "--ext-diff", "--color=always", entry.value })
  end)
  builtin.git_commits(opts)
end

-- Commits qui ont touché le fichier courant, limités à ce fichier
function M.bcommits(opts)
  opts = opts or {}
  local fichier = vim.api.nvim_buf_get_name(0)
  opts.previewer = apercu("Commit du fichier (difftastic)", nil, function(entry)
    return git({ "show", "--ext-diff", "--color=always", entry.value, "--", fichier })
  end)
  builtin.git_bcommits(opts)
end

-- Fichiers modifiés : diff par rapport à HEAD, fichier entier s'il n'est pas suivi
function M.status(opts)
  opts = opts or {}
  local racine = racine_git()
  opts.previewer = apercu("Modifications (difftastic)", racine, function(entry)
    if entry.status == "??" then
      return vim.list_extend(vim.deepcopy(difft), { "/dev/null", entry.value })
    end
    return git({ "diff", "--ext-diff", "HEAD", "--", entry.value })
  end)
  builtin.git_status(opts)
end

-- Remises (stash) : contenu de chaque remise
function M.stash(opts)
  opts = opts or {}
  opts.previewer = apercu("Remise (difftastic)", nil, function(entry)
    return git({ "stash", "show", "--patch", "--ext-diff", entry.value })
  end)
  builtin.git_stash(opts)
end

return M
