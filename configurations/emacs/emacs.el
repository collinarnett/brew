; -*- lexical-binding: t; -*-
;; disable gui elements
(menu-bar-mode -1)
(scroll-bar-mode -1)
(tool-bar-mode -1)
(global-display-line-numbers-mode)

(display-line-numbers-mode +1)

;; Show trailing whitespace only in programming and writing buffers
(add-hook 'prog-mode-hook (lambda () (setq show-trailing-whitespace t)))
(add-hook 'org-mode-hook (lambda () (setq show-trailing-whitespace t)))
(add-hook 'markdown-mode-hook (lambda () (setq show-trailing-whitespace t)))

;; Performance settings for lsp-mode
(setq gc-cons-threshold 100000000)
(setq read-process-output-max (* 1024 1024))

;; https://idiomdrottning.org/bad-emacs-defaults
(make-directory "~/.emacs_backups/" t)
(make-directory "~/.emacs_autosave/" t)
(setq auto-save-file-name-transforms '((".*" "~/.emacs_autosave/" t)))
(setq backup-directory-alist '(("." . "~/.emacs_backups/")))
(setq backup-by-copying t)

(setq require-final-newline t)

;; Auto-refresh buffers when the underlying file changes — important so the
;; GUI emacs picks up writes made by the --fg-daemon via newt/* helpers.
(setq global-auto-revert-non-file-buffers t)
(setq auto-revert-verbose nil)
(global-auto-revert-mode 1)


;; Fix packages not found when using tramp.
;; tramp-own-remote-path reads the remote login shell's PATH, but on NixOS that
;; capture is unreliable (noisy zsh login: keychain banner, "can't change option:
;; zle"), so direnv/nix — which live only in Nix profile dirs, not /bin — go
;; missing and remote `direnv exec` server launches fail with exit 127. Pin the
;; stable Nix profile dirs explicitly so direnv (per-user profile) and nix
;; (system profile) are always on TRAMP's remote PATH.
(require 'tramp-sh)
(setq tramp-remote-path
      (append tramp-remote-path
 	       '(tramp-own-remote-path
 		 "/run/current-system/sw/bin"
 		 "/etc/profiles/per-user/collin/bin")))

;; Fix flycheck opening on the right
(add-to-list 'display-buffer-alist
             '("\\*Flycheck errors\\*"
               ;; Reuse an existing window or create a new one at the bottom:
               (display-buffer-reuse-window display-buffer-at-bottom)
               ;; Optionally set the desired height:
               (window-height . 0.3)))

(use-package bind-key
  :ensure t
  :config
  (add-to-list 'same-window-buffer-names "*Personal Keybindings*"))

;; git
(use-package magit
  :config
  (setq magit-define-global-key-bindings 'recommended))

;; tabs
(use-package all-the-icons
  :demand t)
(use-package centaur-tabs
  :demand
  :after (all-the-icons)
  :config
  (centaur-tabs-headline-match)
  (centaur-tabs-enable-buffer-reordering)
  (centaur-tabs-change-fonts "FiraCode" 120)
  (centaur-tabs-mode t)
  :custom
  (centaur-tabs-set-icons t)
  (centaur-tabs-height 30)
  (centaur-tabs-set-close-button nil)
  (centaur-tabs-style "bar")
  (centaur-tabs-show-new-tab-button nil)
  (centaur-tabs-set-bar 'under)
  ;; Note: If you're not using Spacmeacs, in order for the underline to display
  ;; correctly you must add the following line:
  (x-underline-at-descent-line t)
  :bind
  ("C-<prior>" . centaur-tabs-backward)
  ("C-<next>" . centaur-tabs-forward))

(use-package monet)

;; for eat terminal backend:
(use-package eat :ensure t
  :bind
  (("C-c t" . eat-project)
   ("C-c T" . eat))
  :config
  (defun my/eat-fix-fringes-h ()
    "Properly set fringes and margins for eat buffers to fix terminal width."
    (setq-local left-margin-width 0 right-margin-width 0
                left-fringe-width 0 right-fringe-width 0)
    (dolist (window (get-buffer-window-list))
      (set-window-fringes window 0 0)
      (set-window-margins window 0 0))
    (display-line-numbers-mode -1))
  (add-hook 'eat-mode-hook #'my/eat-fix-fringes-h))

;; ghostel terminal (libghostty-vt); nixpkgs builds the native module from
;; source, shadowing the MELPA prebuilt-binary download.
(declare-function ghostel--redraw-now "ghostel")
(use-package ghostel :ensure t
  :bind
  (("C-c g" . ghostel)
   :map project-prefix-map
   ("m" . ghostel-project)
   ("M" . ghostel-project-list-buffers))
  :config
  (require 'ghostel)
  (add-to-list 'project-switch-commands '(ghostel-project "Ghostel") t))

(use-package evil-ghostel :ensure t
  :after (ghostel evil)
  :hook (ghostel-mode . evil-ghostel-mode))

;; install claude-code.el
(use-package claude-code :ensure t
  :after (eat monet)
  :custom
  (claude-code-terminal-backend 'eat)
  (claude-code-enable-notifications t)
  :config
  (defun my-claude-notify (title message)
    "Display a Linux notification with sound using notify-send and paplay."
    (when (executable-find "notify-send")
      (call-process "notify-send" nil nil nil title message))
    (when (executable-find "paplay")
      (call-process "paplay" nil nil nil
                    "/run/current-system/sw/share/sounds/freedesktop/stereo/message.oga")))
  (setq claude-code-notification-function #'my-claude-notify)
  (add-hook 'claude-code-process-environment-functions #'monet-start-server-function)
  (monet-mode 1)
  (claude-code-mode)
  :bind ("C-c c" . claude-code-transient))

;; chatgpt integration
(use-package f)
(use-package gptel
  :after (f)
  :bind
  ("C-c l" . gptel)
  :config
  (setq gptel-api-key (f-read-text "/run/secrets/emacs_oai_key" 'utf-8)))

;; mode line
(use-package moody
  :config
  (setq x-underline-at-descent-line t)
  (moody-replace-mode-line-buffer-identification)
  (moody-replace-vc-mode)
  (moody-replace-eldoc-minibuffer-message-function))

;; font
(set-frame-font "FiraCode 12" nil t)

;; vim keybinds
(use-package evil
  :demand t
  :init
  (setq evil-want-keybinding nil)
  :config
  (evil-mode 1))

(use-package evil-collection
  :after (evil)
  :config
  (evil-collection-init)
  ;; Remove org-agenda-mode from emacs state so evil keybindings work
  (setq evil-emacs-state-modes (delq 'org-agenda-mode evil-emacs-state-modes)))

;; theme
(use-package dracula-theme
  :config
  (load-theme 'dracula t))

;; required for lsp-mode
(use-package yasnippet)

;; search
(use-package rg
  :config
  (rg-enable-default-bindings))

;; lsp support
(use-package lsp-mode
  :hook
  (sh-mode . lsp-deferred)
  :custom
  (lsp-ruff-server-command '("ruff" "server" "--preview")))

(use-package lsp-ui
  :after (lsp-mode))

;; error checking
(use-package flycheck
  :init (global-flycheck-mode)
  :config
  (setq flycheck-idle-change-delay 1)
  (setq flycheck-check-syntax-automatically '(save idle-change)))


;; mindmap
(use-package htmlize)

(require 'ob-haskell)


(use-package org-roam
  :demand t
  :custom
  (org-roam-directory (file-truename "/home/collin/org/roam/"))
  (org-roam-completion-everywhere t)
  :bind (("C-c n l" . org-roam-buffer-toggle)
         ("C-c n f" . org-roam-node-find)
         ("C-c n g" . org-roam-graph)
         ("C-c n i" . org-roam-node-insert)
         ("C-c n c" . org-roam-capture)
         :map org-roam-dailies-map
         ("Y" . org-roam-dailies-capture-yesterday)
         ("T" . org-roam-dailies-capture-tomorrow))
  :bind-keymap
  ("C-c n d" . org-roam-dailies-map)
  :config
  (setq org-roam-dailies-directory "/home/collin/org/roam/")
  (setq my-publish-time 0)   ; see the next section for context
  (defun roam-publication-wrapper (plist filename pubdir)
    (org-html-publish-to-html plist filename pubdir)
    (setq my-publish-time (cadr (current-time))))
  (require 'seq)

  (defun filter-backlinks (ast)
    (cl-destructuring-bind (type &rest items) ast
      (cons type
            (seq-filter
             (lambda (it)
               (let* ((link (car it))
                      (file (when (and (stringp link)
                                       (string-match "\\[\\[file:\\([^][|]+\\)\\]" link))
                              (expand-file-name (match-string 1 link) org-roam-directory))))
		 (or (null file)
                     (not (seq-some
                           (lambda (n)
                             (and (string= (org-roam-node-file n) file)
                                  (org-roam-backlinks-get n)))
                           (org-roam-node-list))))))
             items))))
  (defun roam-sitemap (title list)
    (concat "#+OPTIONS: ^:nil author:nil html-postamble:nil\n"
            "#+SETUPFILE: ./simple_inline.theme\n"
            "#+TITLE: " title "\n\n"
            (org-list-to-org (filter-backlinks list))))
  (setq org-publish-project-alist
    `(("roam"
       :base-directory "~/org/roam/"
       :base-extension "org"
       :recursive t
       :auto-sitemap t
       :sitemap-function  roam-sitemap
       :stiemap-style list
       :sitemap-title     "Roam notes"
       :exclude "\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)\\.org"
       :publishing-function roam-publication-wrapper
       :publishing-directory "~/org/roam/site/"
       :exclude-tags ("noexport")
       :style "<link rel=\"stylesheet\" href=\"../other/mystyle.cs\" type=\"text/css\">")))
  (defun org-roam-custom-link-builder (node)
    (let ((file (org-roam-node-file node)))
      (concat (file-name-base file) ".html")))
  (setq org-roam-graph-link-builder 'org-roam-custom-link-builder)

  (setq org-confirm-babel-evaluate nil)
  (setq org-roam-capture-templates
	'(
	  ("d" "default" plain "%?"
	   :target (file+head "%<%Y%m%d%H%M%S>-${slug}.org"
			      "#+title: ${title}\n")
	   :unnarrowed t)
	  ("l"  ;; A key to trigger this template, e.g., "l" for "LeetCode".
           "LeetCode Problem"
           plain
           ;; The body of the capture template:
           ;; ------------------------------------------------------------
           "
	   * [[%^{LeetCode URL}][Problem %^{Problem Number}. %^{Problem Title}]]
	   ** Brute Force Solution
	   #+begin_src python
	   %?
	   #+end_src

	   *** Explanation
	   Describe your brute force approach here.

	   - Time Complexity:
	   - Space Complexity:

	   ** Optimal Solution

	   *** Algorithm Name:
	   (Explain the name of the algorithm if relevant, e.g., Boyer–Moore, Two-Pointer, etc.)

	   #+begin_src python
	   #+end_src

	   *** Explanation
	   Describe your optimal approach here.

	   - Time Complexity:
	   - Space Complexity:
	   "
           ;; ------------------------------------------------------------
           ;; Where to store the new note file:
           :if-new
           (file+head
            "leetcode/${slug}.org"          ;; Creates a file leetcode/your-problem-title.org
            "#+title: Problem %^{Problem Number}. %^{Problem Title}\n")
           :immediate-finish nil
           :jump-to-captured t)))
  ;; If you're using a vertical completion framework, you might want a more informative completion interface
  (setq org-roam-node-display-template (concat "${title:*} " (propertize "${tags:10}" 'face 'org-tag)))
  (org-roam-db-autosync-mode)

  (require 'org-roam-dailies) ;; Ensure the keymap is available
  (require 'org-roam-export)
  ;; If using org-roam-protocol
  (require 'org-roam-protocol))

(defun brew/create-recap-note (range-label body-path)
  "Create an org-roam recap node for RANGE-LABEL with body from BODY-PATH.
RANGE-LABEL is `YYYY-MM-DD' or `YYYY-MM-DD..YYYY-MM-DD'.
Returns the absolute path to the created (or existing) file."
  (let* ((slug (replace-regexp-in-string "\\.\\." "_to_" range-label))
         (filename (format "recap-%s.org" slug))
         (target (expand-file-name filename org-roam-directory))
         (body (with-temp-buffer
                 (insert-file-contents body-path)
                 (buffer-string))))
    (unless (file-exists-p target)
      (org-roam-capture-
       :node (org-roam-node-create :title (format "Recap %s" range-label))
       :templates `(("r" "recap" plain ,body
                     :target (file+head ,filename
                                        ,(format "#+title: Recap %s\n#+filetags: :recap:\n\n" range-label))
                     :immediate-finish t
                     :unnarrowed t
                     :jump-to-captured nil))))
    target))

(defun brew/clock-in (project date day time)
  "Start an org-clock on today's PROJECT timesheet session heading.
DATE is `YYYY-MM-DD'.  DAY is the 3-letter weekday.  TIME is `HH:MM'.
Creates the daily file via `org-roam-capture-' if missing, appends a
`** session TIME' heading under `* Timesheet', sets `:CLOCK_IN:' to
`DATE DAY TIME', and calls `org-clock-in' so the modeline shows the
running clock.  Returns the absolute file path."
  (let* ((file-date (replace-regexp-in-string "-" "_" date))
         (filename (format "%s_%s.org" project file-date))
         (target (expand-file-name filename org-roam-directory))
         (title (format "%s %s" (capitalize project) date))
         (stamp (format "%s %s %s" date day time)))
    (unless (file-exists-p target)
      (org-roam-capture-
       :node (org-roam-node-create :title title)
       :templates `(("t" "timesheet" plain "* Timesheet\n"
                     :target (file+head ,filename
                                        ,(format "#+title: %s\n\n" title))
                     :immediate-finish t
                     :unnarrowed t
                     :jump-to-captured nil))))
    (with-current-buffer (find-file-noselect target)
      (save-excursion
        (goto-char (point-min))
        (unless (re-search-forward "^\\* Timesheet" nil t)
          (goto-char (point-max))
          (unless (bolp) (insert "\n"))
          (insert "* Timesheet\n"))
        (goto-char (point-max))
        (unless (bolp) (insert "\n"))
        (insert (format "** session %s\n" time))
        (forward-line -1)
        (org-set-property "CLOCK_IN" stamp)
        (org-clock-in))
      (save-buffer))
    target))

(defun brew/clock-out (project stamp)
  "Close the org-clock on PROJECT's session heading identified by STAMP.
STAMP is the `:CLOCK_IN:' property value (`DATE DAY TIME').  Returns the
absolute file path.  If the session is not the currently-active clock
(e.g. a subsequent `org-clock-in' already closed it), this is a no-op
on the clock but still returns the file path so callers can locate the
heading to attach task descriptions."
  (let* ((files (directory-files org-roam-directory t
                                 (format "^%s_[0-9_]+\\.org$"
                                         (regexp-quote project))))
         (target (cl-find-if
                  (lambda (f)
                    (with-current-buffer (find-file-noselect f)
                      (save-excursion
                        (goto-char (point-min))
                        (re-search-forward
                         (format "^[ \t]*:CLOCK_IN:[ \t]+%s[ \t]*$"
                                 (regexp-quote stamp))
                         nil t))))
                  files)))
    (unless target
      (error "No session with CLOCK_IN=%s in project %s" stamp project))
    (with-current-buffer (find-file-noselect target)
      (when (and (org-clocking-p)
                 (eq (marker-buffer org-clock-marker) (current-buffer)))
        (save-excursion
          (goto-char (marker-position org-clock-marker))
          (org-back-to-heading t)
          (when (equal (org-entry-get nil "CLOCK_IN") stamp)
            (org-clock-out))))
      (save-buffer))
    target))

(use-package org-journal
  :defer t
  :init
  ;; Change default prefix key; needs to be set before loading org-journal
  (setq org-journal-prefix-key "C-c j ")
  :config
  (setq org-journal-dir "~/org/journal/"
        org-journal-date-format "%A, %d %B %Y"))

(use-package hydra)
(use-package org-fc
  :custom
  (org-fc-directories '("/home/collin/org/"))
  :bind ("C-c f" . org-fc-hydra/body)
  :config
  (require 'org-fc-hydra)
  (require 'org-fc-keymap-hint)
  ;; Keybindings for org-fc-review-flip-mode
  (evil-define-minor-mode-key '(normal insert emacs) 'org-fc-review-flip-mode
    (kbd "RET") 'org-fc-review-flip
    (kbd "n") 'org-fc-review-flip
    (kbd "s") 'org-fc-review-suspend-card
    (kbd "q") 'org-fc-review-quit)

  ;; Keybindings for org-fc-review-rate-mode
  (evil-define-minor-mode-key '(normal insert emacs) 'org-fc-review-rate-mode
    (kbd "a") 'org-fc-review-rate-again
    (kbd "h") 'org-fc-review-rate-hard
    (kbd "g") 'org-fc-review-rate-good
    (kbd "e") 'org-fc-review-rate-easy
    (kbd "s") 'org-fc-review-suspend-card
    (kbd "q") 'org-fc-review-quit))


;; todo highlighting
;; (use-package hl-todo
;;   :config (setq hl-todo-keyword-faces '(("TODO"   . "#FFB86C"))))

;; (use-package flycheck-hl-todo
;;   :init
;;   (flycheck-hl-todo-setup))

;; text completion
(use-package company
  :config
  (setq company-idle-delay 0.2
	company-tooltip-limit 10
	company-minimum-prefix-length 2)
  (add-hook 'after-init-hook 'global-company-mode))

(use-package helm-lsp :commands helm-lsp-workspace-symbol)

(use-package which-key
  :config
  (which-key-mode))

;; json
(use-package json-mode
  :mode "\\.json\\'")

;; terraform
(use-package terraform-mode
  ;; if using straight
  ;; :straight t

  ;; if using package.el
  ;; :ensure t
  :custom (terraform-indent-level 4)
  :hook (terraform-mode . lsp-deferred))

;; scala — https://scalameta.org/metals/docs/editors/emacs
;; `metals' is provided per-project, not by the OS: add it to the project's Nix
;; devshell so `metals', the JDK, sbt/mill and scala all come from the same flake.
;; lsp-metals resolves the server via `executable-find', and envrc makes the
;; project's devshell binaries buffer-local, so opening a .scala file in a direnv
;; project Just Works with no per-project Emacs configuration.
;;
;; metals server `-J' options are intentionally not set: the nixpkgs metals
;; wrapper runs `java ... -cp <classpath> Main', so `-J' flags would land after
;; the main class and be ignored. To set metals.* system properties, add them to
;; the devshell's metals (e.g. a wrapper) or JAVA_TOOL_OPTIONS there.
(use-package lsp-metals
  :preface
  ;; lsp-mode reads these per buffer, so setting them buffer-locally confines
  ;; semantic tokens to Scala. Enabled globally, lsp-mode also requests them
  ;; from servers that advertise the capability but reject the request, such as
  ;; haskell-language-server with its semanticTokens plugin off, and its error
  ;; handler re-queues the request forever, pinning a core. Modifier faces are
  ;; off because metals sends `abstract', which maps to `keyword'.
  (defun brew/lsp-metals-semantic-tokens ()
    (setq-local lsp-semantic-tokens-enable t)
    (setq-local lsp-semantic-tokens-apply-modifiers nil))
  :custom
  (lsp-metals-enable-semantic-highlighting t)
  :hook
  (scala-mode . brew/lsp-metals-semantic-tokens)
  (scala-mode . lsp-deferred))

(use-package scala-mode
  :interpreter ("scala" . scala-mode))

;; Drive sbt from within Emacs; Metals uses the same build underneath.
(use-package sbt-mode
  :commands (sbt-start sbt-command)
  :config
  ;; sbt's supershell TUI breaks sbt-mode's comint buffer; turn it off.
  (setq sbt:program-options '("-Dsbt.supershell=false")))

;; python
(use-package python-mode
  :mode "\\.py\\'"
  :hook (python-mode . lsp-deferred))

(use-package lsp-pyright
  :ensure t
  :custom
  (lsp-pyright-langserver-command "pyright"))

;; pylsp settings (built into lsp-mode, not a separate package)
(setq lsp-pylsp-plugins-mypy-enabled t)

(use-package python-pytest)

;; jupyter notebooks
(defvar brew/ein-server-tokens (make-hash-table :test #'equal)
  "Jupyter server auth token keyed by \"host:port\".
Cribbed from `jupyter server list --json' so requests can carry an
Authorization header instead of relying on ein's curl cookie jar,
which concurrent requests corrupt (ein's own ein:query-xsrf-cache
docstring concedes the race).")

(defun brew/ein-server-token-key (url)
  "Return the `brew/ein-server-tokens' key for URL."
  (let ((parsed (url-generic-parse-url url)))
    (format "%s:%s" (url-host parsed) (url-port parsed))))

(defun brew/ein-process-refresh-processes ()
  "Populate `ein:%processes%' from `jupyter server list --json'.
Replacement for `ein:process-refresh-processes': jupyter-server 2.x
renamed the notebook_dir field to root_dir, and ein (sunset upstream)
still reads notebook_dir only, crashing with \(wrong-type-argument
stringp nil) on every open while a server is already running.
Also stashes each server's token in `brew/ein-server-tokens'."
  (clrhash ein:%processes%)
  (cl-loop for line in (condition-case err
                           (apply #'process-lines
                                  ein:jupyter-server-command
                                  (append (split-string (or ein:jupyter-server-use-subcommand ""))
                                          '("list" "--json")))
                         (error (ein:log 'info "ein:process-refresh-processes: %s" err) nil))
           do (cl-destructuring-bind
                  (&key pid url root_dir notebook_dir token &allow-other-keys)
                  (ein:json-read-from-string line)
                (when-let* ((dir (or root_dir notebook_dir)))
                  (when (and (stringp token) (not (string-empty-p token)))
                    (puthash (brew/ein-server-token-key (ein:url url))
                             token brew/ein-server-tokens))
                  (puthash (directory-file-name dir)
                           (make-ein:$process :pid pid
                                              :url (ein:url url)
                                              :dir (directory-file-name dir))
                           ein:%processes%)))))

(defun brew/ein-query-token-auth (fn url settings &optional securep)
  "Add an Authorization token header to ein REST calls when known.
Token-authenticated requests are exempt from jupyter's cookie and
XSRF checks, so they survive the cookie-jar corruption that makes
ein's contents/session queries fail with HTTP 403."
  (let ((settings (funcall fn url settings securep)))
    (when-let* ((token (gethash (brew/ein-server-token-key url)
                                brew/ein-server-tokens))
                ((not (assoc "Authorization" (plist-get settings :headers)))))
      (setq settings
            (plist-put settings :headers
                       (cons (cons "Authorization" (format "token %s" token))
                             (plist-get settings :headers)))))
    settings))

(use-package ein
  :mode ("\\.ipynb\\'" . ein:ipynb-mode)
  :commands (ein:run ein:login)
  :custom
  (ein:jupyter-default-kernel "python3")
  (ein:jupyter-server-use-subcommand "server")
  :config
  (advice-add 'ein:process-refresh-processes :override
              #'brew/ein-process-refresh-processes)
  (advice-add 'ein:query-prepare-header :around
              #'brew/ein-query-token-auth)
  (dolist (fn '(ein:process-open-notebook
                ein:process-refresh-processes
                ein:jupyter-server-start
                ein:jupyter-server--run
                ein:jupyter-process-lines
                ein:run
                ein:login))
    (advice-add fn :around #'envrc-propagate-environment))
  (add-hook 'find-file-hook #'ein:process-find-file-callback))

;; haskell
(defun brew/lsp-haskell-nix-develop-wrapper (argv)
  "Launch the Haskell language server inside the project's Nix devShell.
When a flake.nix dominates `default-directory', run ARGV through
`nix develop <root> --command' so haskell-language-server-wrapper and its
GHC detection see the full devShell.  Without this, a remote (TRAMP) session
runs HLS with a bare shell PATH that lacks the devShell's GHC, and the wrapper
fails with \"Couldn't find a working/matching GHC installation.\"

`nix' is referenced by its absolute system-profile path so the command
resolves regardless of TRAMP's remote PATH.  On NixOS that PATH lacks the Nix
profile dirs, and neither `tramp-own-remote-path' (unreliable: noisy zsh login)
nor envrc fixes it here — envrc's `tramp-get-remote-path' advice actually
overrides `tramp-remote-path' with a captured devShell path, so pinning dirs
there has no effect for this launch.  An absolute path sidesteps all of it.
`file-local-name' strips the TRAMP prefix so the dir arg is valid remotely."
  (if-let ((root (locate-dominating-file default-directory "flake.nix")))
      (append (list "/run/current-system/sw/bin/nix" "develop"
                    (file-local-name (expand-file-name root))
                    "--command")
              argv)
    argv))

(use-package lsp-haskell
  :custom
  (lsp-haskell-server-wrapper-function #'brew/lsp-haskell-nix-develop-wrapper)
  :hook
  (haskell-mode . lsp-deferred)
  (haskell-literate-mode . lsp-deferred))

;; `evil-shift-width' (used by the < / > operators) and `tab-width' are
;; buffer-local and default to 4 and 8, with no built-in link to a major mode's
;; indentation.  The active engine here is haskell-indentation-mode, which
;; indents by `haskell-indentation-left-offset' (2); mirror that into both so
;; visual-mode shifting and tab display stay in step with automatic indentation.
;; This lives in a hook rather than :config/:custom because those set global
;; values once at load, whereas these variables must be set per buffer.
(defun brew/haskell-sync-indent-widths ()
  (setq-local evil-shift-width haskell-indentation-left-offset
              tab-width haskell-indentation-left-offset))

(use-package haskell-mode
  :hook
  (haskell-mode . interactive-haskell-mode)
  (haskell-mode . brew/haskell-sync-indent-widths)
  :mode "\\.hs\\'")

(use-package reformatter)

(use-package ormolu
  :bind
  (:map haskell-mode-map
	("C-c r" . ormolu-format-buffer)))

;; tidal
(use-package tidal
  :config
  (setq tidal-interpreter "tidal")
  (setq tidal-boot-script-path "/nix/store/vb6a29270572fxwbm54dyj2wfgsxqiq7-source/BootTidal.hs" )
  :mode ("\\.tidal\\'" . tidal-mode))

;; nix
(use-package nix-mode
  :hook
  (nix-mode . lsp-deferred)
  :custom
  (lsp-nix-server 'nixd)
  :config
  (setq nix-indent-offset 2)
  :mode ("\\.nix\\'" "\\.nix.in\\'"))
(use-package nix-drv-mode
  :ensure nix-mode
  :mode "\\.drv\\'")
(use-package nix-shell
  :ensure nix-mode
  :commands (nix-shell-unpack nix-shell-configure nix-shell-build))
(use-package nix-repl
  :ensure nix-mode
  :commands (nix-repl))

;; docker
(use-package dockerfile-mode)

;; minibuffer completion
(global-set-key (kbd "C-x C-f") #'helm-find-files)
(use-package helm
  :init
  (helm-mode 1))

;; dashboard
(use-package dashboard
  :config
  (dashboard-setup-startup-hook)
  :custom
  (dashboard-icon-type 'all-the-icons)
  (dashboard-set-heading-icons t)
  (dashboard-set-file-icons t)
  (dashboard-startup-banner
   (let ((hostname (system-name)))
     (pcase hostname
       ("ghoul" "/home/collin/brew/configurations/emacs/ghoul_dracula.png")
       ("azathoth" "/home/collin/brew/configurations/emacs/azathoth_dracula.png")
       (_ "/home/collin/brew/configurations/emacs/hydra.txt"))))
  (dashboard-projects-backend 'projectile)
  (dashboard-items '((recents  . 5)
			  (bookmarks . 5)
			  (projects . 10)))
  (dashboard-image-banner-max-height 512)
  (dashboard-center-content t))

;; project management
(use-package projectile
  :ensure t
  :custom
  (projectile-project-search-path '("~/projects/" "~/work_projects/"))
  :config
  (setq projectile-indexing-method 'alien)
  (define-key projectile-mode-map (kbd "C-c C-p") 'projectile-command-map)
  (global-set-key (kbd "C-c p") 'projectile-command-map)
  (projectile-mode +1)
  (projectile-discover-projects-in-search-path))

(use-package helm-projectile
  :after projectile
  :ensure t)

;; setup pinentry for gpg signing
(use-package pinentry)
;; pinentry-gtk-2 diverts to $TMPDIR/emacs$UID/pinentry when INSIDE_EMACS is set,
;; and pinentry-start deletes whatever socket is bound there. Answering the
;; prompt needs a frame, so the interactive instance claims the path.
(unless (daemonp) (pinentry-start))

;; direnv intergration
(use-package envrc
  :hook
  (after-init . envrc-global-mode)
  :config
  (setq envrc-remote t)
  ;; 1.  All Babel execution that happens during export

  (advice-add #'org-babel-execute-src-block :around #'envrc-propagate-environment)
  (advice-add 'org-babel-exp-src-block :around #'envrc-propagate-environment)
  (advice-add 'org-export-as :around #'envrc-propagate-environment)
  (advice-add 'org-html-export-to-html :around #'envrc-propagate-environment)
  ;; 2.  Any direct compiler-detection that ob-haskell (or haskell-mode) does
;; Add this to your configuration
  (advice-add 'org-babel-execute:haskell :around #'envrc-propagate-environment)
  (advice-add 'org-babel-haskell-initiate-session :around #'envrc-propagate-environment)
  (advice-add 'org-babel-prep-session:haskell :around #'envrc-propagate-environment)
  (advice-add 'org-babel-haskell-evaluate :around #'envrc-propagate-environment)
  (advice-add 'org-babel-variable-assignments:haskell :around #'envrc-propagate-environment)
  (advice-add 'org-babel-expand-body:haskell :around #'envrc-propagate-environment)
  (advice-add 'org-babel-haskell--session-buffer :around #'envrc-propagate-environment)
  (advice-add 'org-babel-haskell--buffer-contents :around #'envrc-propagate-environment))


;; smart parenthesis
(use-package smartparens
  :config
  (require 'smartparens-config)
  (smartparens-global-mode t))

;; common lisp
(use-package slime
  :config
  (setq inferior-lisp-program "sbcl"
	slime-completion-at-point-functions 'slime-fuzzy-complete-symbol))

(use-package typescript-mode
  :mode
  "\\.tsx\\'"
  :hook
  (tsx-ts-mode . lsp-deffered)
  :custom
  (typescript-indent-level 2))

;; futhark
(use-package futhark-mode
  :mode
  "\\.fut\\'"
  :hook
  (furthark-mode . eglot-ensure))

;; go
(use-package go-mode
  :mode
  "\\.go\\'"
  :hook ((go-mode . lsp-deferred)))
;;(before-save . lsp-format-buffer)
;;(before-save . lsp-organize-imports))

;; org
(use-package org
  :bind
  ("C-c a" . org-agenda)
  ("C-c C-x C-i" . org-clock-in)
  ("C-c C-x C-o" . org-clock-out)
  :config
  (setq fill-column 80)
  (setq org-agenda-files '("~/org/roam/"))
  ;; TODO states matching taskwarrior workflow
  (setq org-todo-keywords
        '((sequence "TODO(t)" "ACTIVE(a)" "WAITING(w)" "|" "DONE(d)" "CANCELLED(c)")))
  (setq org-enforce-todo-dependencies t)
  (setq org-agenda-dim-blocked-tasks t)
  :hook
  (org-mode . auto-fill-mode))

;; markdown
(use-package markdown-mode
  :config
  (setq fill-column 80)
  :hook
  (markdown-mode . auto-fill-mode)
  :mode ("README\\.md\\'" . gfm-mode)
  :init (setq markdown-command "pandoc"))

;; Spell checking
(use-package jinx
  :hook
  (org-mode . jinx-mode)
  (markdown-mode . jinx-mode))

;; Ligature support
(use-package ligature
  :config
  ;; Enable the "www" ligature in every possible major mode
  (ligature-set-ligatures 't '("www"))
  ;; Enable traditional ligature support in eww-mode, if the
  ;; `variable-pitch' face supports it
  (ligature-set-ligatures 'eww-mode '("ff" "fi" "ffi"))
  ;; Enable all Cascadia and Fira Code ligatures in programming modes
  (ligature-set-ligatures 'prog-mode
                          '(;; == === ==== => =| =>>=>=|=>==>> ==< =/=//=// =~
                            ;; =:= =!=
                            ("=" (rx (+ (or ">" "<" "|" "/" "~" ":" "!" "="))))
                            ;; ;; ;;;
                            (";" (rx (+ ";")))
			    ;; && &&&
			    ("&" (rx (+ "&")))
			    ;; !! !!! !. !: !!. != !== !~
			    ("!" (rx (+ (or "=" "!" "\." ":" "~"))))
			    ;; ?? ??? ?:  ?=  ?.
			    ("?" (rx (or ":" "=" "\." (+ "?"))))
			    ;; %% %%%
			    ("%" (rx (+ "%")))
			    ;; |> ||> |||> ||||> |] |} || ||| |-> ||-||
			    ;; |->>-||-<<-| |- |== ||=||
			    ;; |==>>==<<==<=>==//==/=!==:===>
			    ("|" (rx (+ (or ">" "<" "|" "/" ":" "!" "}" "\]"
					    "-" "=" ))))
			    ;; \\ \\\ \/
			    ("\\" (rx (or "/" (+ "\\"))))
			    ;; ++ +++ ++++ +>
			    ("+" (rx (or ">" (+ "+"))))
			    ;; :: ::: :::: :> :< := :// ::=
			    (":" (rx (or ">" "<" "=" "//" ":=" (+ ":"))))
			    ;; // /// //// /\ /* /> /===:===!=//===>>==>==/
			    ("/" (rx (+ (or ">"  "<" "|" "/" "\\" "\*" ":" "!"
					    "="))))
			    ;; .. ... .... .= .- .? ..= ..<
			    ("\." (rx (or "=" "-" "\?" "\.=" "\.<" (+ "\."))))
			    ;; -- --- ---- -~ -> ->> -| -|->-->>->--<<-|
			    ("-" (rx (+ (or ">" "<" "|" "~" "-"))))
			    ;; *> */ *)  ** *** ****
			    ("*" (rx (or ">" "/" ")" (+ "*"))))
			    ;; www wwww
			    ("w" (rx (+ "w")))
			    ;; <> <!-- <|> <: <~ <~> <~~ <+ <* <$ </  <+> <*>
			    ;; <$> </> <|  <||  <||| <|||| <- <-| <-<<-|-> <->>
			    ;; <<-> <= <=> <<==<<==>=|=>==/==//=!==:=>
			    ;; << <<< <<<<
			    ("<" (rx (+ (or "\+" "\*" "\$" "<" ">" ":" "~"  "!"
					    "-"  "/" "|" "="))))
			    ;; >: >- >>- >--|-> >>-|-> >= >== >>== >=|=:=>>
			    ;; >> >>> >>>>
			    (">" (rx (+ (or ">" "<" "|" "/" ":" "=" "-"))))
			    ;; #: #= #! #( #? #[ #{ #_ #_( ## ### #####
			    ("#" (rx (or ":" "=" "!" "(" "\?" "\[" "{" "_(" "_"
					 (+ "#"))))
			    ;; ~~ ~~~ ~=  ~-  ~@ ~> ~~>
			    ("~" (rx (or ">" "=" "-" "@" "~>" (+ "~"))))
			    ;; __ ___ ____ _|_ __|____|_
			    ("_" (rx (+ (or "_" "|"))))
			    ;; Fira code: 0xFF 0x12
			    ("0" (rx (and "x" (+ (in "A-F" "a-f" "0-9")))))
			    ;; Fira code:
			    "Fl"  "Tl"  "fi"  "fj"  "fl"  "ft"
			    ;; The few not covered by the regexps.
			    "{|"  "[|"  "]#"  "(*"  "}#"  "$>"  "^="))
  ;; Enables ligature checks globally in all buffers. You can also do it
  ;; per mode with `ligature-mode'.
  (global-ligature-mode t))

;; Auto-indent
;; (use-package aggressive-indent
;;   :hook
;;   (emacs-lisp-mode . aggressive-indent-mode)
;;   (python-mode . aggressive-indent-mode)
;;   :config
;;   (global-aggressive-indent-mode 1))

;; For use when lsp does not contain formatter methods
;; (use-package format-all
;;   :hook
;;   (prog-mode . format-all-mode)
;;   (python-mode . (lambda ()
;; 		   (setq-local format-all-formatters '(("Python" (ruff))))))
;;   (nix-mode . (lambda ()
;; 		(setq-local format-all-formatters '(("Nix" (alejandra "--quiet")))))))

(use-package yaml-mode)


(use-package reformatter
  :hook (python-mode . ruff-format-on-save-mode)
  :config
  ;; ruff resolves pyproject.toml by walking up from --stdin-filename.
  ;; reformatter's default input file is a temp path under /tmp, where ruff
  ;; finds no config and falls back to its built-in line-length of 88. Pass the
  ;; buffer's own path so the project's line-length applies. Content still
  ;; arrives on stdin; --stdin-filename only steers config discovery.
  (reformatter-define ruff-format :program "ruff"
    :args (list "format" "--stdin-filename"
                (or buffer-file-name "stdin.py") "-")))

;; Custom Functions

(defun copy-envrc-and-setup-direnv ()
  "Copy .envrc from ~/projects/flake-templates/.envrc to a specified directory, create a .direnv directory there, and run `direnv-allow`."
  (interactive)
  (let ((source-file "~/projects/flake-templates/.envrc")
        (target-dir (read-directory-name "Specify target directory (default: current directory): " default-directory)))
    ;; Copy the .envrc file to the target directory
    (copy-file source-file (expand-file-name ".envrc" target-dir) t)
    ;; Create the .direnv directory in the target directory
    (make-directory (expand-file-name ".direnv" target-dir) t)
    ;; Change to the target directory
    (let ((default-directory target-dir))
      ;; Run direnv-allow
      (envrc-allow))
    ;; Notify the user
    (message "Copied .envrc to %s, created .direnv, and ran direnv-allow." target-dir)))

(defun smerge-keep-all-upper ()
  "Keep upper version for all conflicts in buffer."
  (interactive)
  (save-excursion
    (goto-char (point-min))
    (while (ignore-errors (not (smerge-next)))
      (smerge-keep-upper))))


(use-package ob-mermaid
  :config
  (org-babel-do-load-languages
   'org-babel-load-languages
   '((mermaid . t)
     (scheme . t)
     (python . t)
     (haskell . t))))


;;; emacs.el ends here
