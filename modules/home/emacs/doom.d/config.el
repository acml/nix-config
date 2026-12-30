;;; $DOOMDIR/config.el --- My personal configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; Naming follows Doom: `my/' prefix, `-h' for hook functions, `-a' for advice.
;; `my/host' and `my/work-host-p' are defined in init.el.

;;; Code:

;;; Helpers

(defconst my/macos-p (featurep :system 'macos))

(defconst my/wsl-p
  (and (featurep :system 'linux)
       (or (getenv "WSL_DISTRO_NAME")
           (file-exists-p "/proc/sys/fs/binfmt_misc/WSLInterop"))))

(defconst my/gui-p (or (daemonp) (display-graphic-p)))

(defconst my/home-row-keys
  '(?a ?r ?s ?t ?d ?h ?n ?e ?i ?o ?w ?f ?p ?l ?u ?y)
  "Selection keys for avy and ace-window (Colemak).")

(defun my/nerd-glyphs-p ()
  "Non-nil if Nerd Font glyphs can be displayed."
  (char-displayable-p ?\uf47c))

(defmacro my/run-idle-in-buffer! (secs &rest body)
  "Run BODY after SECS idle, in the current buffer, if it's still live."
  (declare (indent 1))
  (let ((buffer (make-symbol "buffer")))
    `(let ((,buffer (current-buffer)))
       (run-with-idle-timer
        ,secs nil
        (lambda ()
          (when (buffer-live-p ,buffer)
            (with-current-buffer ,buffer ,@body)))))))

;;; General settings

(setq user-full-name    "Ahmet Cemal Özgezer"
      user-mail-address "ozgezer@gmail.com"
      abbrev-file-name (concat doom-user-dir "abbrevs.el")
      save-abbrevs nil
      auth-source-cache-expiry nil      ; default is 7200 (2h)
      custom-file (file-name-concat doom-local-dir "custom.el")
      delete-by-moving-to-trash t
      elisp-fontify-semantically t
      hippie-expand-try-functions-list '(try-expand-list
                                         try-expand-dabbrev-visible
                                         try-expand-dabbrev
                                         try-expand-all-abbrevs
                                         try-expand-dabbrev-all-buffers
                                         try-complete-file-name-partially
                                         try-complete-file-name
                                         try-expand-dabbrev-from-kill
                                         try-expand-whole-kill
                                         try-expand-line
                                         try-complete-lisp-symbol-partially
                                         try-complete-lisp-symbol)
      next-error-message-highlight t
      save-interprogram-paste-before-kill t
      scroll-margin 3
      truncate-string-ellipsis "…"
      window-combination-resize t       ; resize all windows, not just current
      x-stretch-cursor t
      xref-history-storage 'xref-window-local-history)

(setq-default display-line-numbers-type 'relative
              display-line-numbers-grow-only t
              display-line-numbers-width-start t)

;; `undo-fu' sets its own limits when it loads, so these have to come later.
(after! undo-fu
  (setq undo-limit         16000000
        undo-strong-limit  24000000
        undo-outer-limit  240000000))

(after! gcmh
  (setq gcmh-high-cons-threshold    (* 128 1024 1024)
        gcmh-idle-delay             5
        gcmh-auto-idle-delay-factor 20))

(add-hook 'doom-after-init-hook
          (defun my/load-custom-h ()
            (load custom-file 'noerror 'nomessage))
          99)

(add-hook! 'doom-first-input-hook
  (defun my/setup-global-modes-h ()
    (repeat-mode 1)
    (global-subword-mode 1)
    (setq-default abbrev-mode t)))

;;; Fonts, frame and splash image

(when my/gui-p
  (let ((size (cond (my/macos-p     13.0)
                    (my/work-host-p 10.8)
                    (t              12.0))))
    (setq doom-font (font-spec :family "Iosevka Comfy" :size size)
          doom-big-font (font-spec :family "Iosevka Comfy"
                                   :size (if my/macos-p 26.0 20.0))
          doom-variable-pitch-font (font-spec :family "Overpass Nerd Font"
                                              :size size)
          doom-serif-font (font-spec :family "BlexMono Nerd Font"
                                     :size size :weight 'light)))

  (add-hook! 'doom-after-init-hook
    (defun my/set-random-splash-image-h ()
      (when-let* ((images (directory-files
                           (file-name-concat doom-user-dir "splash")
                           t "^[^.].+\\.\\(?:png\\|svg\\|jpe?g\\)\\'" t)))
        (setq fancy-splash-image (seq-random-elt images))))))

(add-to-list 'initial-frame-alist '(fullscreen . maximized))

(load! "+ui")

;;; Files, history and version control

(add-hook! 'doom-first-file-hook
  (defun my/enable-vc-h ()
    (setq vc-handled-backends '(Git))))

(defadvice! my/vc-refresh-state-a (fn)
  "Skip VC refresh for remote, transient, encrypted or huge buffers."
  :around #'vc-refresh-state
  (when (and buffer-file-name
             (not (file-remote-p buffer-file-name))
             (not (string-match-p "\\`/\\(?:tmp\\|nix/store\\)/" buffer-file-name))
             (not (string-suffix-p ".gpg" buffer-file-name))
             (< (buffer-size) (* 4 1024 1024)))
    (funcall fn)))

(after! vc-hooks
  (setq vc-ignore-dir-regexp
        (concat vc-ignore-dir-regexp "\\|\\`/[^/|:]+:")))

(after! recentf
  (setq recentf-max-saved-items 80)
  (add-to-list 'recentf-exclude
               (concat "\\(?:"
                       "\\`" (regexp-quote
                              (file-name-as-directory
                               (expand-file-name doom-local-dir)))
                       "\\|\\`/[^/|:]+:"
                       "\\|/tmp/"
                       "\\|/nix/store/"
                       "\\|/\\.direnv/"
                       "\\|/result\\(?:-[a-z]+\\)?/"
                       "\\|/node_modules/"
                       "\\|\\.\\(?:gz\\|zst\\|elc\\|eln\\)\\'"
                       "\\|/log/build-[0-9TZ:+-]+\\.log\\'"
                       "\\)")))

(after! autorevert
  (setq auto-revert-avoid-polling t
        auto-revert-stop-on-user-input t))

(after! savehist
  (setq history-length 200))

;;; Windows

(use-package! windmove
  :after-call doom-first-input-hook
  :config
  (setq windmove-wrap-around t)
  (windmove-default-keybindings '(shift))
  (windmove-swap-states-default-keybindings '(shift ctrl)))

(use-package! winum
  :after-call doom-first-input-hook
  :config
  (winum-mode 1)
  (cl-loop for n from 1 to 9
           for command = (intern (format "winum-select-window-%d" n))
           do (map! :n (format "s-%d" n) command
                    :leader
                    :n (number-to-string n) command
                    :n (format "w%d" n) command)))

(set-popup-rules!
  '(("^\\*info\\*" :size 82 :side right :select t :quit t)
    ("^\\*\\(?:Wo\\)?Man " :size 82 :side right :select t :quit t)
    ("^\\*surveyor" :size 82 :side right :select t :quit t)))

(after! persp-mode
  (persp-mode-tab-bar-mode 1)

  (defun my/persp-tab-bar-sync-h (&rest _)
    "Show the tab bar only when there is more than one workspace."
    (let ((show (and (cdr (+workspace-list-names)) t)))
      (unless (eq show (and tab-bar-mode t))
        (tab-bar-mode (if show 1 -1)))))

  (add-hook 'persp-names-cache-changed-functions #'my/persp-tab-bar-sync-h)
  (add-hook 'persp-activated-functions #'my/persp-tab-bar-sync-h)
  (my/persp-tab-bar-sync-h))

(map! :when (modulep! :ui workspaces)
      :map doom-leader-workspace-map
      :desc "Swap Left"  "<" #'+workspace/swap-left
      :desc "Swap Right" ">" #'+workspace/swap-right)

;;; Editing

(defun my/suffix-overlap (inserted rest)
  "Length of the longest suffix of INSERTED that is a prefix of REST."
  (cl-loop for len downfrom (min (length inserted) (length rest)) above 0
           when (string-suffix-p (substring rest 0 len) inserted) return len
           finally return 0))

(defvar he-string-end)

(defun my/he-strip-duplicate-suffix-a (args)
  "Don't let `he-substitute-string' duplicate the rest of the line.
ARGS is its argument list, (STRING &optional TRANS-CASE)."
  (cl-destructuring-bind (string &optional trans-case) args
    (let ((rest (save-excursion
                  (goto-char he-string-end)
                  (buffer-substring-no-properties (point) (line-end-position)))))
      (list (substring string 0 (- (length string)
                                   (my/suffix-overlap string rest)))
            trans-case))))

(advice-add #'he-substitute-string :filter-args #'my/he-strip-duplicate-suffix-a)

(map! [remap dabbrev-expand]  #'hippie-expand
      [remap upcase-word]     #'upcase-dwim
      [remap downcase-word]   #'downcase-dwim
      [remap capitalize-word] #'capitalize-dwim
      [remap zap-to-char]     #'zap-up-to-char)

(after! evil
  (setq evil-vsplit-window-right t      ; switch to the new window after
        evil-split-window-below t))     ; splitting

;; Tree-sitter based expand-region.
(map! :v "v" #'expreg-expand
      :v "V" #'expreg-contract)

(after! avy
  (setq avy-all-windows 'all-frames
        avy-all-windows-alt nil
        avy-keys my/home-row-keys))

(use-package! beginend
  :hook (doom-first-buffer . beginend-global-mode))

(defun my/toggle-line-highlight ()
  "Highlight the current line, or remove its highlight."
  ;; Adapted from https://stackoverflow.com/a/14454756 (PascalVKooten, modified
  ;; by community; retrieved 2026-02-18; CC BY-SA 3.0).
  (interactive)
  (let ((beg (line-beginning-position))
        (end (1+ (line-end-position))))
    (if (seq-some (lambda (ov) (overlay-get ov 'my/line-highlight))
                  (overlays-in beg end))
        (remove-overlays beg end 'my/line-highlight t)
      (let ((ov (make-overlay beg end)))
        (overlay-put ov 'face 'highlight)
        (overlay-put ov 'my/line-highlight t)))))

(map! "<f12>" #'my/toggle-line-highlight)

(after! which-key
  (setq which-key-idle-delay 0.3
        which-key-idle-secondary-delay 0.05)
  (dolist (rule '(;; Collapse the nine winum entries into one.
                  (("\\(.*\\)1" . "winum-select-window-1") . ("\\11..9" . "Switch to window 1..9"))
                  ((nil . "winum-select-window-[2-9]") . t)
                  (("" . "\\`+?evil[-:]?\\(?:a-\\)?\\(.*\\)") . (nil . "\\1"))
                  (("\\`g s" . "\\`evilem--?motion-\\(.*\\)") . (nil . "\\1"))))
    (add-to-list 'which-key-replacement-alist rule)))

;;; Clipboard (Wayland, needs wl-clipboard)

(defvar my/wl-copy-process nil
  "Live `wl-copy' process, or nil.")

(defvar my/wl-copy-program nil)
(defvar my/wl-paste-program nil)

(defun my/wl-copy (text)
  "Put TEXT on the Wayland clipboard."
  (when (process-live-p my/wl-copy-process)
    (kill-process my/wl-copy-process))
  (setq my/wl-copy-process
        (make-process :name "wl-copy" :buffer nil
                      :command (list my/wl-copy-program "-f" "-n")
                      :connection-type 'pipe
                      :coding 'utf-8-unix :noquery t))
  (process-send-string my/wl-copy-process text)
  (process-send-eof my/wl-copy-process))

(defun my/wl-paste ()
  "Return the Wayland clipboard's text, unless Emacs itself owns it."
  (unless (process-live-p my/wl-copy-process)
    (with-work-buffer
      (when (zerop (call-process my/wl-paste-program nil t nil "-n"))
        (let ((text (string-trim-right (buffer-string) "[\r\n]+")))
          (unless (string-empty-p text) text))))))

(defun my/wayland-clipboard-setup ()
  "Use `wl-copy' and `wl-paste' for the clipboard, if installed."
  (setq my/wl-copy-program (executable-find "wl-copy")
        my/wl-paste-program (executable-find "wl-paste"))
  (when (and my/wl-copy-program my/wl-paste-program)
    (setq interprogram-cut-function #'my/wl-copy
          interprogram-paste-function #'my/wl-paste)))

(when (or (getenv "WAYLAND_DISPLAY")
          (equal (getenv "XDG_SESSION_TYPE") "wayland"))
  (add-hook! 'doom-first-input-hook
    (run-with-idle-timer 1 nil #'my/wayland-clipboard-setup)))

;;; Completion and search

;; For `project-find-regexp', xref reference search and Dired's `Q' and `A'.
(setq xref-search-program 'ripgrep)

(after! embark
  (setq prefix-help-command #'embark-prefix-help-command))

(setq marginalia-align-offset 2)

(after! vertico-multiform
  (add-to-list 'vertico-multiform-categories '(embark-keybinding grid)))

(after! consult
  (consult-customize
   +default/search-project +default/search-other-project
   +default/search-project-for-symbol-at-point
   +default/search-cwd +default/search-other-cwd
   +default/search-notes-for-symbol-at-point
   +default/search-emacsd
   consult-bookmark consult-line consult-buffer consult-imenu
   :preview-key '(:debounce 0.2 any))
  (setq consult-async-refresh-delay 0.05
        consult-async-input-throttle 0.15))

;;; Programming

(use-package! google-c-style
  :hook ((c-mode-common . google-set-c-style)
         (c-mode-common . google-make-newline-indent)))

(after! tramp
  (setq tramp-verbose 1))

(load! "+dired")

(after! eglot
  ;; Called on every LSP message, with nothing to do once the events buffer is
  ;; disabled.
  (advice-add 'jsonrpc--log-event :override #'ignore)

  (setq eglot-sync-connect nil
        eglot-report-progress nil
        eglot-extend-to-xref t
        jsonrpc-default-request-timeout 30)

  (let ((nil-lsp '("nil" "--stdio" :initializationOptions
                   (:nil (:nix (:flake (:autoArchive t)))))))
    (set-eglot-client! 'nix-mode    nil-lsp)
    (set-eglot-client! 'nix-ts-mode nil-lsp)))

(setq-hook! 'go-ts-mode-hook
  eglot-workspace-configuration '(:gopls (:staticcheck t)))

(after! eldoc
  (setq eldoc-idle-delay 0.4
        eldoc-echo-area-use-multiline-p nil
        eldoc-echo-area-display-truncation-message nil))

(after! indent-bars
  (setq indent-bars-color                   '(highlight :face-bg t :blend 0.15)
        indent-bars-color-by-depth          '(:regexp "outline-\\([0-9]+\\)" :blend 1)
        indent-bars-highlight-current-depth '(:blend 0.5)
        indent-bars-starting-column         nil
        indent-bars-width-frac              0.1))

(use-package! ll-debug
  :commands (ll-debug-comment-region-or-line
             ll-debug-copy-and-comment-region-or-line
             ll-debug-insert
             ll-debug-mode
             ll-debug-revert
             ll-debug-toggle-comment-region-or-line
             ll-debug-uncomment-region-or-line)
  :config
  (setcdr (assq 'c++-mode ll-debug-statement-alist)
          (cdr (assq 'c-mode ll-debug-statement-alist))))

(use-package! scopeline
  :commands (scopeline-mode)
  :init
  (defun my/scopeline-maybe-h ()
    "Enable `scopeline-mode' only in small, local tree-sitter buffers."
    (when (and (string-suffix-p "-ts-mode" (symbol-name major-mode))
               (not (file-remote-p default-directory))
               (< (buffer-size) 250000))
      (scopeline-mode 1)))
  (add-hook! 'doom-first-file-hook
    (add-hook 'prog-mode-hook #'my/scopeline-maybe-h)))

(use-package! rainbow-mode
  :hook ((css-mode scss-mode sass-mode less-css-mode web-mode conf-mode) . rainbow-mode))

(defvar-local my/breadcrumb-icon-cache nil)

(use-package! breadcrumb
  :when (modulep! :tools lsp +eglot)
  :hook (prog-mode . my/breadcrumb-maybe-h)
  :init
  (defun my/breadcrumb-maybe-h ()
    (when (and (not (file-remote-p default-directory))
               (< (buffer-size) (* 512 1024)))
      (breadcrumb-local-mode 1)))
  :config
  (after! nerd-icons
    (defun my/breadcrumb-invalidate-icon-cache-h (&rest _)
      (setq my/breadcrumb-icon-cache nil))

    (add-hook! '(after-revert-hook
                 after-set-visited-file-name-hook
                 doom-load-theme-hook)
               #'my/breadcrumb-invalidate-icon-cache-h)

    (defadvice! my/breadcrumb-project-crumbs-a ()
      "Show only the file's icon instead of its project path."
      :override #'breadcrumb-project-crumbs
      (or my/breadcrumb-icon-cache
          (setq my/breadcrumb-icon-cache
                (if (display-graphic-p)
                    (concat " " (if buffer-file-name
                                    (nerd-icons-icon-for-file buffer-file-name)
                                  (nerd-icons-icon-for-mode major-mode)))
                  ""))))

    (defadvice! my/breadcrumb-add-icon-a (fn node more &rest args)
      "Prefix each imenu crumb with an icon."
      :around #'breadcrumb--format-ipath-node
      (let ((string (apply fn node more args)))
        (cond ((not more)
               (propertize (concat (nerd-icons-codicon
                                    "nf-cod-symbol_field"
                                    :face 'breadcrumb-imenu-leaf-face)
                                   " " string)
                           'breadcrumb-dont-shorten t
                           'breadcrumb-with-icon t))
              ((fboundp 'nerd-icons-corfu--get-by-kind)
               (propertize (concat (nerd-icons-corfu--get-by-kind
                                    (intern (downcase string)) nil)
                                   " " string)
                           'breadcrumb-with-icon t))
              (string))))

    (defadvice! my/breadcrumb-summarize-a (crumbs cutoff separator)
      "Shorten crumbs that don't fit, keeping their icons."
      :override #'breadcrumb--summarize
      (string-join
       (nreverse
        (cl-loop for available = (- cutoff used)
                 for (crumb . more) on (reverse crumbs)
                 for seplen = (if more (length separator) 0)
                 for shorten-p = (unless (get-text-property
                                          0 'breadcrumb-dont-shorten crumb)
                                   (> (+ (length crumb) seplen) available))
                 for toadd = (cond ((not shorten-p) crumb)
                                   ((get-text-property 0 'breadcrumb-with-icon crumb)
                                    (substring crumb 0 3))
                                   (t (substring crumb 0 1)))
                 sum (+ (length toadd) seplen) into used
                 collect toadd))
       separator))))

(after! projectile
  (setq projectile-project-root-functions '(projectile-root-local
                                            projectile-root-marked
                                            projectile-root-top-down
                                            projectile-root-bottom-up
                                            projectile-root-top-down-recurring)
        projectile-enable-caching t
        projectile-enable-cmake-presets t
        projectile-ignored-projects '("~/" "/nix/store/")
        projectile-project-search-path '(("~/.nix-config/" . 0)
                                         ("~/Projects/" . 3)
                                         ("~/Work/" . 2)))
  (projectile-register-project-type
   'my/exercism-lua '(".exercism" ".busted" "HELP.md" "README.md")
   :project-file '("?*.lua")
   :test "busted -v"
   :test-suffix "_spec"))

(map! "<f5>"   #'projectile-run-project
      "<f8>"   #'projectile-repeat-last-command
      "<S-f8>" #'projectile-compile-project)

(define-key key-translation-map (kbd "<f6>") (kbd "C-p"))
(define-key key-translation-map (kbd "<f7>") (kbd "C-n"))

(setq +workspaces-switch-project-function #'dired)

(defadvice! my/envrc-global-mode-ignore-dead-a (fn &rest args)
  "Tolerate a transient dead buffer during first project open.
`dired-noselect' runs `doom-first-file-hook' mid-creation, so the
globalized mode's buffer walk can select an already-killed dirvish
buffer.  Buffers still get envrc via `envrc-mode' when visited."
  :around #'envrc-global-mode
  (condition-case err
      (apply fn args)
    (error
     (unless (equal (cadr err) "Selecting deleted buffer")
       (signal (car err) (cdr err))))))

;; Load during idle time what would otherwise stall the first `find-file'.
(doom-load-packages-incrementally
 '(browse-url ffap dired dired-aux package package-lint envrc eglot))

;;; Logs and ANSI colors

(defconst my/hide-dos-eol-table
  (let ((table (make-display-table)))
    (aset table ?\^M [])
    table)
  "Display table that hides ^M characters.")

(defun my/hide-dos-eol ()
  "Don't show ^M in files with mixed UNIX and DOS line endings."
  (interactive)
  (setq buffer-display-table my/hide-dos-eol-table))

(defun my/ansi-color ()
  "Color the ANSI escape sequences in the region or whole buffer.
The sequences are hidden, not removed."
  (interactive)
  (let ((ansi-color-context-region nil)
        (inhibit-read-only t)
        (modified (buffer-modified-p)))
    (ansi-color-apply-on-region
     (if (use-region-p) (region-beginning) (point-min))
     (if (use-region-p) (region-end) (point-max))
     t)
    (when buffer-read-only
      (set-buffer-modified-p modified))))

(defvar my/log-eager-colorize-limit (* 2 1024 1024)
  "Larger log buffers are colorized incrementally during idle time.")

(defvar my/log-colorize-chunk-size (* 256 1024)
  "Characters to colorize per idle cycle in large log buffers.")

(defvar-local my/log-colorized-to nil
  "Position up to which ANSI colors have been applied.")

(defvar-local my/log-colorize-timer nil
  "Idle timer colorizing a large log buffer in the background.")

(defun my/log-cancel-timer-h ()
  (when (timerp my/log-colorize-timer)
    (cancel-timer my/log-colorize-timer)
    (setq my/log-colorize-timer nil)))

(defun my/log-colorize-chunk (buffer)
  "Colorize the next chunk of BUFFER, then schedule the one after."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when (derived-mode-p 'my/log-mode)
        (my/log-cancel-timer-h)
        (let* ((start (or my/log-colorized-to (point-min)))
               (end (save-excursion
                      (goto-char (min (+ start my/log-colorize-chunk-size)
                                      (point-max)))
                      (line-end-position)))
               (ansi-color-context-region nil)
               (inhibit-modification-hooks t)
               (buffer-undo-list t))
          (when (< start end)
            (ansi-color-apply-on-region start end t)
            (setq my/log-colorized-to end))
          (when (< end (point-max))
            (setq my/log-colorize-timer
                  (run-with-idle-timer 0.1 nil #'my/log-colorize-chunk buffer))))))))

(defun my/log-colorize-tail-h ()
  "Colorize the content appended since the last call."
  (let ((beg (min (or my/log-colorized-to (point-min)) (point-max)))
        (ansi-color-context-region nil))
    (ansi-color-apply-on-region beg (point-max) t)
    (setq my/log-colorized-to (point-max))))

(define-derived-mode my/log-mode fundamental-mode "Log"
  "Major mode for log files: hide DOS line endings and colorize ANSI escapes."
  (my/hide-dos-eol)
  (setq-local auto-revert-verbose nil)
  (if (< (buffer-size) my/log-eager-colorize-limit)
      (progn
        (my/ansi-color)
        (setq my/log-colorized-to (point-max)))
    (my/log-colorize-chunk (current-buffer)))
  (add-hook 'after-revert-hook #'my/log-colorize-tail-h nil t)
  (add-hook 'kill-buffer-hook #'my/log-cancel-timer-h nil t)
  ;; Only tail large, recently modified logs, not arbitrary `.log' artifacts.
  (when (and buffer-file-name
             (not (file-remote-p buffer-file-name))
             (> (buffer-size) (* 1024 1024)))
    (when-let* ((mtime (file-attribute-modification-time
                        (file-attributes buffer-file-name)))
                ((< (float-time (time-since mtime)) 3600)))
      (auto-revert-tail-mode 1))))

(add-to-list 'auto-mode-alist '("\\.log\\'" . my/log-mode))

;;; Git

(load! "+magit")

;;; Documents and Org

(add-hook! '(org-mode-hook LaTeX-mode-hook markdown-mode-hook
             gfm-mode-hook Info-mode-hook)
  (defun my/mixed-pitch-h ()
    (my/run-idle-in-buffer! 0.4 (mixed-pitch-mode 1))))

(use-package! markdown-ts-mode
  :mode ("\\.md\\'" "\\.mdx\\'" "\\.markdown\\'")
  :config
  (require 'markdown-ts-mode-x))

(add-hook! 'markdown-ts-mode-hook
  (add-hook 'before-save-hook #'markdown-toc-refresh-toc nil t))

(map! :leader
      :desc "Obvious (Toggle Comments)" :n "t o" #'obvious-mode
      :desc "Generate diagram" :n "o g" #'surveyor)

(evil-set-initial-state 'surveyor-diagram-mode 'normal)

(after! surveyor
  ;; An intercept map, so that these beat evil-snipe's s/S.
  (map! :map surveyor-diagram-mode-map
        "r" #'surveyor-regenerate
        "s" #'surveyor-show-source
        "w" #'surveyor-copy-source
        "S" #'surveyor-save-image
        "E" #'surveyor-open-externally
        "+" #'surveyor-zoom-in
        "=" #'surveyor-zoom-in
        "-" #'surveyor-zoom-out
        "0" #'image-transform-fit-to-window
        "q" #'quit-window)
  (evil-make-intercept-map surveyor-diagram-mode-map 'normal)

  ;; Wheel events must NOT go through the intercept map.
  (map! :map surveyor-diagram-mode-map
        :n "<wheel-down>"  #'surveyor-wheel-down
        :n "<wheel-up>"    #'surveyor-wheel-up
        :n "<wheel-right>" #'surveyor-wheel-right
        :n "<wheel-left>"  #'surveyor-wheel-left)

  (add-hook 'surveyor-diagram-mode-hook #'evil-normalize-keymaps 90))

(after! deft
  (setq deft-recursive t
        deft-directory (or (bound-and-true-p org-roam-directory) org-directory)))

;; Must be set before Org loads.
(setq org-directory (expand-file-name "~/Documents/org/")
      org-agenda-files (list org-directory
                             (expand-file-name "~/Documents/worg/")))

(after! org
  (setq org-ellipsis (and my/gui-p (my/nerd-glyphs-p) " \uf107")
        org-latex-pdf-process '("tectonic -X compile --outdir=%o -Z shell-escape -Z continue-on-errors %f")
        org-startup-folded 'show2levels)
  (add-to-list 'org-modules 'org-habit))

(after! org-agenda
  (org-load-modules-maybe t))

(add-hook! 'org-mode-hook
  (defun my/org-preview-images-h ()
    "Preview images if there is one near the start of a local file."
    (my/run-idle-in-buffer! 0.3
      (unless (file-remote-p default-directory)
        (org-with-wide-buffer
         (goto-char (point-min))
         (when (re-search-forward
                "\\[\\[\\(?:file:\\)?[^]]+\\.\\(?:png\\|jpe?g\\|svg\\|gif\\|webp\\)"
                (min (point-max) (+ (point-min) 8192)) t)
           (org-link-preview-region nil nil (point-min) (point-max)))))))
  (defun my/org-block-capf-h ()
    (my/run-idle-in-buffer! 0.5
      (org-block-capf-add-to-completion-at-point-functions))))

(use-package! org-glossary
  :commands (org-glossary-mode org-glossary-insert-term-definition)
  :init
  (map! :map org-mode-map
        :localleader
        :desc "Glossary mode" "G" #'org-glossary-mode))

(defvar-local my/org-roam-sync-timer nil
  "Timer for the debounced Org-roam database sync.")

(defun my/org-roam-schedule-db-sync-h ()
  "Update the database for this file after 2s of idleness."
  (when (timerp my/org-roam-sync-timer)
    (cancel-timer my/org-roam-sync-timer))
  (setq my/org-roam-sync-timer
        (run-with-idle-timer 2 nil #'org-roam-db-update-file buffer-file-name)))

(after! org-roam
  (setq org-roam-db-update-on-save nil)
  (add-hook! 'org-roam-find-file-hook
    (add-hook 'after-save-hook #'my/org-roam-schedule-db-sync-h nil t)))

;;; Applications

(after! calendar
  (setq calendar-location-name "Istanbul, Turkey"
        calendar-latitude 41.168602
        calendar-longitude 29.047024))

(after! daemons
  (require 'evil-collection-daemons)
  (dolist (mode-map '(daemons-mode-map daemons-output-mode-map))
    (evil-collection-define-key '(normal visual) mode-map
      "e" 'daemons-enable-at-point
      "d" 'daemons-disable-at-point
      "u" 'daemons-systemd-toggle-user)))

(use-package! exercism
  :commands (exercism)
  :init
  (map! :leader :desc "Exercism" :n "o x" #'exercism)
  :config
  (setq exercism-directory "~/Projects/exercism"))

;; These flags are buffer-local, hence `setq-default'.
(after! proced
  (setq proced-auto-update-interval 2)
  (setq-default proced-enable-color-flag t
                proced-tree-flag t
                proced-auto-update-flag 'visible))

(use-package! turkish :commands (turkish-mode))

(after! ztree
  (setq ztree-diff-additional-options '("-w")
        ztree-draw-unicode-lines t
        ztree-show-number-of-children t))

(use-package! emureader
  :unless my/macos-p
  :mode ("\\.\\(?:pdf\\|epub\\|mobi\\|fb2\\|xps\\|cbz\\|odt\\|docx\\|pptx\\|xlsx\\)\\'"
         . emureader-mode)
  :config
  (evil-set-initial-state 'emureader-mode 'normal)
  (map! :map emureader-mode-map
        :n "j"  #'emureader-scroll-down-or-next-page
        :n "k"  #'emureader-scroll-up-or-prev-page
        :n "h"  #'emureader-scroll-left
        :n "l"  #'emureader-scroll-right
        :n "gg" #'emureader-first-page
        :n "G"  #'emureader-last-page
        :n "+"  #'emureader-enlarge-size
        :n "-"  #'emureader-shrink-size
        :n "0"  #'emureader-reset-size
        :n "W"  #'emureader-fit-to-width
        :n "H"  #'emureader-fit-to-height
        :n ":"  #'emureader-goto-page
        :n "q"  #'quit-window
        :n "Q"  #'emureader-close-doc))

(map! :leader :desc "Translate" :n "o c" #'gt-translate)

(after! gt
  (setopt gt-langs '(de en tr)
          gt-buffer-render-follow-p t
          gt-default-translator (gt-translator
                                 :taker   (gt-taker :text 'buffer :pick 'paragraph)
                                 :engines (list (gt-bing-engine))
                                 :render  (gt-buffer-render))))

(after! (gt evil)
  (add-hook! 'gt-buffer-render-init-hook
    (toggle-truncate-lines -1)
    (evil-define-key '(normal visual insert emacs) gt-buffer-render-local-map
      "q" #'kill-buffer-and-window)))

;;; Sidebars and terminals

(setq +treemacs-git-mode 'deferred)

(defconst my/treemacs-ignored-regexp
  (rx (or (seq "." (or "o" "psd" "aux" "ptc" "fdb_latexmk" "fls" "synctex.gz"
                       "toc" "glg" "glo" "gls" "glsdefs" "ist" "acn" "acr" "alg"
                       "mw" "pdfa.xmpi")
               eos)
          "/_minted-"
          (seq "/.auctex-auto" eos)
          (seq "/_region_." (or "log" "tex") eos)))
  "Paths matching this are hidden in Treemacs.")

(defun my/treemacs-ignored-p (_file path)
  (string-match-p my/treemacs-ignored-regexp path))

(after! treemacs
  (setq treemacs-position 'right
        treemacs-width 40
        treemacs-recenter-after-file-follow 'on-distance
        treemacs-recenter-after-project-expand 'on-distance)
  (treemacs-define-RET-action 'file-node-open   #'treemacs-visit-node-in-most-recently-used-window)
  (treemacs-define-RET-action 'file-node-closed #'treemacs-visit-node-in-most-recently-used-window)
  (add-to-list 'treemacs-ignored-file-predicates #'my/treemacs-ignored-p)
  (run-with-idle-timer 1 nil #'treemacs-follow-mode))

(load! "+speedbar")

(add-hook! 'ghostel-mode-hook
  (defun my/setup-terminal-font-h ()
    (buffer-face-set '(:family "IosevkaTerm Nerd Font"))))

;;; Terminal frames and input

(defvar my/tui-glyphs-done nil)

(defun my/tui-glyph-setup-h (&optional frame)
  "Draw borders with box characters, once a terminal FRAME exists."
  (unless (or my/tui-glyphs-done (display-graphic-p frame))
    (setq my/tui-glyphs-done t)
    (standard-display-unicode-special-glyphs)
    (set-display-table-slot standard-display-table 'vertical-border ?│)
    (set-display-table-slot standard-display-table 'box-down-right (make-glyph-code #x256d))
    (set-display-table-slot standard-display-table 'box-down-left  (make-glyph-code #x256e))
    (set-display-table-slot standard-display-table 'box-up-right   (make-glyph-code #x2570))
    (set-display-table-slot standard-display-table 'box-up-left    (make-glyph-code #x256f))))

(if (daemonp)
    (add-hook 'server-after-make-frame-hook #'my/tui-glyph-setup-h)
  (my/tui-glyph-setup-h))

(add-hook! 'doom-after-init-hook
  (defun my/input-setup-h ()
    (if (display-graphic-p)
        (pixel-scroll-precision-mode 1)
      (xterm-mouse-mode 1)
      (setq xterm-update-cursor t))))

(when my/wsl-p
  (defun my/set-keyboard ()
    "Use the Colemak layout."
    (interactive)
    (start-process "setxkbmap" nil "setxkbmap" "us" "-variant" "colemak"))

  (add-hook! 'doom-after-init-hook
    (defun my/wsl-setup-h ()
      (let ((cmd-exe "/mnt/c/Windows/System32/cmd.exe"))
        (when (file-exists-p cmd-exe)
          (setq browse-url-generic-program  cmd-exe
                browse-url-generic-args     '("/c" "start")
                browse-url-browser-function 'browse-url-generic
                search-web-default-browser  'browse-url-generic)))
      (when my/gui-p
        (map! "<f9>" #'my/set-keyboard)
        (my/set-keyboard)))))

(load! "+ai")

;;; Host and OS specific configuration

(add-hook! 'doom-after-init-hook
  (defun my/load-host-config-h ()
    ;; Optional files named after the host and the OS ("gnu/linux" → "linux").
    (load! my/host nil t)
    (when my/work-host-p
      (load! "work" nil t))
    (load! (file-name-nondirectory (symbol-name system-type)) nil t)))

;;; config.el ends here
