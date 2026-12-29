;;; $DOOMDIR/+magit.el --- Magit -*- lexical-binding: t; -*-

(defvar my/magit-section-visibility-indicators nil
  "Computed lazily inside `after! magit'.")

(after! magit
  (setq transient-values '((magit-rebase "--autostash" "--autosquash")
                           (magit-pull   "--autostash" "--rebase"))
        magit-process-popup-time 3
        my/magit-section-visibility-indicators `((magit-fringe-bitmap> . magit-fringe-bitmapv)
                                                 (,(if (my/nerd-glyphs-p) "" "...") . t)))
  (add-transient-hook! 'magit-status-mode-hook
    (magit-add-section-hook 'magit-status-sections-hook
                            'magit-insert-worktrees
                            'magit-insert-status-headers t)
    (magit-add-section-hook 'magit-status-sections-hook
                            'magit-insert-ignored-files
                            'magit-insert-untracked-files
                            nil)
    (setq magit-format-file-function #'magit-format-file-nerd-icons))
  (add-hook 'magit-mode-hook
            (defun my/magit-mode-setup-h ()
              (setq-local left-fringe-width 16
                          magit-section-visibility-indicators
                          my/magit-section-visibility-indicators))))

(after! magit-repos
  (setq magit-repository-directories
        ;; Expanded because multi-magit compares repository paths as strings.
        `((,(expand-file-name "~/.nix-config") . 0)
          (,(expand-file-name "~/.nixpkgs")    . 0)
          (,(expand-file-name "~/Projects")    . 3))
        magit-repolist-columns
        '(("Name" 24 magit-repolist-column-ident nil)
          ("Version" 58 magit-repolist-column-version
           ((:sort magit-repolist-version<)))
          ("Status" 6 magit-repolist-column-flag
           ((:right-align t)))
          ("B<U" 4 magit-repolist-column-unpulled-from-upstream
           ((:right-align t)
            (:sort <)
            (:help-echo "Upstream changes not in branch")))
          ("B>U" 4 magit-repolist-column-unpushed-to-upstream
           ((:right-align t)
            (:pad-right 2)
            (:sort <)
            (:help-echo "Local changes not in upstream")))
          ("Path" 0 magit-repolist-column-path nil))))

(defun my/magit-todos-bootstrap ()
  (require 'magit-todos)
  (magit-todos-mode 1)
  (when-let ((buf (magit-get-mode-buffer 'magit-status-mode)))
    (with-current-buffer buf (magit-refresh))))

(defun my/magit-todos-once-h ()
  (remove-hook 'magit-status-mode-hook #'my/magit-todos-once-h)
  (run-with-idle-timer 0.5 nil #'my/magit-todos-bootstrap))

(use-package! magit-todos
  :defer t
  :init
  (add-hook 'magit-status-mode-hook #'my/magit-todos-once-h)
  (map! (:leader :desc "List project todos" "p t" #'magit-todos-list))
  :config (setq magit-todos-max-items 20
                magit-todos-depth     3
                magit-todos-update    t
                magit-todos-scanner   #'magit-todos--scan-with-rg))

(use-package! multi-magit
  :defer t
  :init
  (map! (:leader :desc "Multi Magit" "g m" #'my/multi-magit-status))
  :config
  ;; Same columns as `magit-list-repositories'.
  (setq multi-magit-repolist-columns (default-value 'magit-repolist-columns))

  (defun my/multi-magit-repositories ()
    "Return all repositories that `multi-magit-list-repositories' would offer."
    (sort (delete-dups (magit-list-repos)) #'string<))

  (defun my/multi-magit-mark ()
    "Select the repository at point and move to the next one."
    (interactive)
    (multi-magit-select-repository
     (or (tabulated-list-get-id) (user-error "There is no repository at point")))
    (tabulated-list-put-tag "*" t))

  (defun my/multi-magit-unmark ()
    "Unselect the repository at point and move to the next one."
    (interactive)
    (multi-magit-unselect-repository
     (or (tabulated-list-get-id) (user-error "There is no repository at point")))
    (tabulated-list-put-tag " " t))

  (defun my/multi-magit-show-selected ()
    "Show the status of the repositories selected in the list."
    (interactive)
    (unless multi-magit-selected-repositories
      (user-error "No repository is selected"))
    (multi-magit-status))

  ;; Order the list like `magit-list-repositories'.
  (add-hook! 'multi-magit-repolist-mode-hook
    (defun my/multi-magit-repolist-sort-h ()
      (setq tabulated-list-sort-key magit-repolist-sort-key)))

  (defvar my/multi-magit-repolist-keys
    '(("toggle"      multi-magit-repolist-toggle-repository (normal . "RET"))
      ("select"      my/multi-magit-mark                    (normal . "m"))
      ("unselect"    my/multi-magit-unmark                  (normal . "u"))
      ("refresh"     multi-magit-list-repositories          (normal . "gr"))
      ("show status" my/multi-magit-show-selected
       (nil . "C-c C-c") (normal . "ZZ")))
    "Keys of the multi-magit repository list, as (LABEL COMMAND (STATE . KEY)...).
Both the bindings and the tips above the list are made from this.")

  ;; evil-collection binds these keys to plain Magit commands in the parent map.
  (pcase-dolist (`(,_label ,command . ,keys) my/multi-magit-repolist-keys)
    (pcase-dolist (`(,state . ,key) keys)
      (evil-define-key* state multi-magit-repolist-mode-map (kbd key) command)
      ;; Graphical frames send [return], which would find the parent's binding.
      (when (equal key "RET")
        (evil-define-key* state multi-magit-repolist-mode-map [return] command))))

  ;; The header line holds the column titles, so show the keys above it.
  (add-hook! 'multi-magit-repolist-mode-hook
    (defun my/multi-magit-repolist-keys-h ()
      (setq-local tab-line-format
                  (concat " "
                          (mapconcat
                           (pcase-lambda (`(,label ,_command . ,keys))
                             (concat (mapconcat
                                      (lambda (key)
                                        (propertize (cdr key)
                                                    'face 'help-key-binding))
                                      keys " or ")
                                     " " label))
                           my/multi-magit-repolist-keys
                           "   "))))))

(defun my/multi-magit-status (&optional select)
  "Show the status of all repositories in a single buffer.
With prefix argument SELECT, choose the repositories from a list first."
  (interactive "P")
  (require 'multi-magit)
  (let ((all (my/multi-magit-repositories))
        (dir default-directory))
    (unless all
      (user-error "No repositories found"))
    (if (not select)
        (progn
          (setq multi-magit-selected-repositories all)
          (multi-magit-status))
      ;; Start from the previous choice, unless that was everything.
      (let ((chosen (seq-filter (lambda (repo) (member repo all))
                                multi-magit-selected-repositories)))
        (setq multi-magit-selected-repositories
              (unless (length= chosen (length all)) chosen)))
      (multi-magit-list-repositories)
      ;; The list buffer is reused, so make `g' refresh this project's list.
      (with-current-buffer "*Multi-Magit Repositories*"
        (setq default-directory dir)))))

(after! git-commit
  (setq git-commit-summary-max-length 68))
