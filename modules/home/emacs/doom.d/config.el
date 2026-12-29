;;; $DOOMDIR/config.el --- My personal configuration -*- lexical-binding: t; -*-
;;; Commentary:

;;; Code:
;; Place your private configuration here! Remember, you do not need to run 'doom
;; sync' after modifying this file!

;;; Cached environment predicates ------------------------------------------------
;; `my/host' and `my/work-host-p' are defined in init.el.
(defconst my/system-type-name
  (car (last (split-string (symbol-name system-type) "/")))
  "Filename (without extension) of OS-specific config.")

(defconst my/macos-p (featurep :system 'macos))

(defconst my/wsl-p
  (and (featurep :system 'linux)
       (or (getenv "WSL_DISTRO_NAME")
           (file-exists-p "/proc/sys/fs/binfmt_misc/WSLInterop")))
  "Cached WSL detection.")

(defconst my/daemon-p (daemonp))
(defconst my/gui-init-p
  (or my/daemon-p (display-graphic-p)))

(when my/daemon-p
  (add-hook 'server-after-make-frame-hook
            (defun my/theme-per-frame ()
              (let ((want (if (display-graphic-p) 'ef-eagle 'ef-dark)))
                (unless (memq want custom-known-themes)
                  (load-theme want t t))            ; load lazily, don't enable
                (unless (eq doom-theme want)
                  (mapc #'disable-theme custom-enabled-themes)
                  (enable-theme want)
                  (setq doom-theme want)
                  (run-hooks 'doom-load-theme-hook))))))

(defconst my/font-size
  (cond (my/macos-p     13.0)
        (my/work-host-p 10.8)
        (t              12.0)))

(defvar my/--nerd-glyphs 'unset)
(defun my/nerd-glyphs-p ()
  (if (eq my/--nerd-glyphs 'unset)
      (setq my/--nerd-glyphs (char-displayable-p ?))
    my/--nerd-glyphs))

(defun my/--prime-nerd-glyphs (&optional _frame) (my/nerd-glyphs-p))

(if my/daemon-p
    (add-hook 'server-after-make-frame-hook #'my/--prime-nerd-glyphs)
  (add-hook 'doom-after-init-hook #'my/--prime-nerd-glyphs 99))

(defsubst my/cache-cap! (table max)
  "Wipe TABLE if it has grown beyond MAX entries (cheap LRU substitute)."
  (when (> (hash-table-count table) max)
    (clrhash table)))

(defmacro my/run-idle-in-buffer! (secs &rest body)
  "Run BODY after SECS idle, in the current buffer, if it's still live."
  (declare (indent 1))
  `(let ((buf (current-buffer)))
     (run-with-idle-timer
      ,secs nil
      (lambda ()
        (when (buffer-live-p buf)
          (with-current-buffer buf ,@body))))))

;; Some functionality uses this to identify you, e.g. GPG configuration, email
;; clients, file templates and snippets.
(setq user-full-name    "Ahmet Cemal Özgezer"
      user-mail-address "ozgezer@gmail.com"
      doom-theme        (if my/gui-init-p 'ef-eagle 'ef-dark)
      abbrev-file-name (concat doom-user-dir "abbrevs.el")
      save-abbrevs nil
      auth-source-cache-expiry nil ; default is 7200 (2h)
      delete-by-moving-to-trash t  ; Delete files to trash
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
      save-interprogram-paste-before-kill t
      scroll-margin                       3
      scroll-preserve-screen-position     t
      truncate-string-ellipsis "…" ; Unicode ellispis are nicer than "...", and also save /precious/ space
      undo-limit         16000000
      undo-strong-limit  24000000
      undo-outer-limit  240000000
      window-combination-resize t  ; take new window space from all other windows (not just current)
      x-stretch-cursor t           ; Stretch cursor to the glyph width
      xref-history-storage 'xref-window-local-history)

(setq-default display-line-numbers-type     'relative
              display-line-numbers-grow-only t
              display-line-numbers-width-start t)

(setq vc-follow-symlinks t)
(add-hook 'doom-first-file-hook
          (defun my/enable-vc-h ()
            (setq vc-handled-backends '(Git))))

(define-advice vc-refresh-state (:around (fn) my/skip-heavy)
  "Skip VC refresh for remote, archive, transient or huge buffers."
  (when (and buffer-file-name
             (file-name-absolute-p buffer-file-name)
             (not (file-remote-p buffer-file-name))
             (not (string-match-p "\\`/\\(?:tmp\\|nix/store\\)/" buffer-file-name))
             (not (string-suffix-p ".gpg" buffer-file-name))
             (< (buffer-size) (* 4 1024 1024)))
    (funcall fn)))

(after! vc-hooks
  (setq vc-ignore-dir-regexp
        (concat vc-ignore-dir-regexp "\\|\\`/[^/|:]+:")))

(when my/gui-init-p
  ;; Doom exposes five (optional) variables for controlling fonts in Doom. Here
  ;; are the three important ones:
  ;;
  ;; + `doom-font'
  ;; + `doom-variable-pitch-font'
  ;; + `doom-big-font' -- used for `doom-big-font-mode'; use this for
  ;;   presentations or streaming.
  ;;
  ;; They all accept either a font-spec, font string ("Input Mono-12"), or xlfd
  ;; font string. You generally only need these two:
  (setq doom-font              (font-spec :family "Iosevka Comfy" :size my/font-size)
        doom-big-font          (font-spec :family "Iosevka Comfy"
                                          :size (if my/macos-p 26.0 20.0))
        doom-variable-pitch-font (font-spec :family "Overpass Nerd Font"
                                            :size my/font-size)
        doom-serif-font        (font-spec :family "BlexMono Nerd Font"
                                          :size my/font-size :weight 'light)))

(add-to-list 'initial-frame-alist '(fullscreen . maximized))

(defvar my/splash-image-dir
  (file-name-concat doom-user-dir "splash")
  "Directory containing splash-image candidates.")

(defvar my/--splash-images-cache nil)

(when my/gui-init-p
  (add-hook 'doom-after-init-hook
            (defun my/set-random-splash-image-h ()
              (remove-hook 'doom-after-init-hook #'my/set-random-splash-image-h)
              (when (file-directory-p my/splash-image-dir)
                (when-let* ((images
                             (or my/--splash-images-cache
                                 (setq my/--splash-images-cache
                                       (directory-files
                                        my/splash-image-dir t
                                        "^[^.].+\\.\\(?:png\\|svg\\|jpe?g\\)\\'"
                                        t)))))
                  (setq fancy-splash-image (seq-random-elt images)))))))

(add-hook 'doom-first-input-hook
          (defun my/setup-global-modes-h ()
            (remove-hook 'doom-first-input-hook #'my/setup-global-modes-h)
            (repeat-mode 1)
            (global-subword-mode 1)
            (setq-default abbrev-mode t)))

(setq custom-file (expand-file-name "custom.el" doom-local-dir))
(defun my/load-custom-h () (load custom-file 'noerror 'nomessage))
(add-hook 'doom-after-init-hook #'my/load-custom-h 99)

;; Whenever you reconfigure a package, make sure to wrap your config in an
;; `after!' block, otherwise Doom's defaults may override your settings. E.g.
;;
;;   (after! PACKAGE
;;     (setq x y))
;;
;; The exceptions to this rule:
;;
;;   - Setting file/directory variables (like `org-directory')
;;   - Setting variables which explicitly tell you to set them before their
;;     package is loaded (see 'C-h v VARIABLE' to look up their documentation).
;;   - Setting doom variables (which start with 'doom-' or '+').
;;
;; Here are some additional functions/macros that will help you configure Doom.
;;
;; - `load!' for loading external *.el files relative to this one
;; - `use-package!' for configuring packages
;; - `after!' for running code after a package has loaded
;; - `add-load-path!' for adding directories to the `load-path', relative to
;;   this file. Emacs searches the `load-path' when you load packages with
;;   `require' or `use-package'.
;; - `map!' for binding new keys
;;
;; To get information about any of these functions/macros, move the cursor over
;; the highlighted symbol at press 'K' (non-evil users must press 'C-c c k').
;; This will open documentation for it, including demos of how they are used.
;; Alternatively, use `C-h o' to look up a symbol (functions, variables, faces,
;; etc).
;;
;; You can also try 'gd' (or 'C-c c d') to jump to their definition and see how
;; they are implemented.

;; to hide autosave file from recent files
(after! recentf
  (setq recentf-auto-cleanup 'never
        recentf-max-saved-items 80)
  (let ((local-dir (file-name-as-directory (expand-file-name doom-local-dir))))
    (push (concat "\\(?:"
                  "\\`" (regexp-quote local-dir)
                  "\\|\\`/[^/|:]+:"
                  "\\|/tmp/"
                  "\\|/nix/store/"
                  "\\|/\\.direnv/"
                  "\\|/result\\(?:-[a-z]+\\)?/"
                  "\\|/node_modules/"
                  "\\|\\.\\(?:gz\\|zst\\|elc\\|eln\\)\\'"
                  "\\|/log/build-[0-9TZ:+-]+\\.log\\'"
                  "\\)")
          recentf-exclude)))

;; auto-revert: only watch local files; saves a thread per remote buffer:
(after! autorevert
  (setq auto-revert-avoid-polling t  ; refresh buffers when files change on disk
        auto-revert-check-vc-info nil; large compiled tags / treesit files: skip the “file changed on disk” poll
        auto-revert-remote-files nil
        auto-revert-stop-on-user-input t))

(after! savehist
  (setq history-length 200)
  (dolist (v '(kill-ring search-ring regexp-search-ring))
    (add-to-list 'savehist-additional-variables v)))

;; Directional window-selection routines
(use-package! windmove
  :after-call doom-first-input-hook
  :config
  (setq windmove-wrap-around t)
  (windmove-default-keybindings '(shift))
  (windmove-swap-states-default-keybindings '(shift ctrl)))

;; (add-hook 'org-shiftup-final-hook 'windmove-up)
;; (add-hook 'org-shiftleft-final-hook 'windmove-left)
;; (add-hook 'org-shiftdown-final-hook 'windmove-down)
;; (add-hook 'org-shiftright-final-hook 'windmove-right)

(use-package! winum
  :after-call doom-first-input-hook
  :config
  (winum-mode 1)
  (dotimes (i 9)
    (let* ((n  (1+ i))
           (fn (intern (format "winum-select-window-%d" n))))
      (map! :n (format "s-%d" n) fn
            :leader
            :n (number-to-string n) fn
            :n (format "w%d" n)     fn))))

(after! gcmh
  (setq gcmh-high-cons-threshold      (* 128 1024 1024)
        gcmh-idle-delay               5
        gcmh-auto-idle-delay-factor   20))

(defun +he-subst-suffix-overlap (ins rem)
  "The longest suffix of the string INS that is a prefix of REM.
This is intended to be used when INS is a newly inserted string and REM is the
remainder of the line, to allow for handling potentially duplicated content."
  (let ((len (min (length ins) (length rem))))
    (while (and (> len 0)
                (not (eq 't (compare-strings ins (- len) nil rem 0 len))))
      (setq len (1- len)))
    len))

(defun +he-suffix-strip-a (args)
  "Filter ARG list for `he-substitute-string', truncating duplicated suffix.
ARGS is the raw argument list (STRING &optional TRANS-CASE)."
  (pcase-let* ((`(,ins &optional ,trans-case) args)
               (rem (save-excursion
                      (goto-char (marker-position he-string-end))
                      (buffer-substring-no-properties
                       (point) (line-end-position))))
               (ov (+he-subst-suffix-overlap ins rem)))
    (when (>= ov 0)
      (setq ins (substring ins 0 (- (length ins) ov))))
    (list ins trans-case)))

(advice-add #'he-substitute-string :filter-args #'+he-suffix-strip-a)

(map! ;; [remap just-one-space]  #'cycle-spacing
 [remap dabbrev-expand]  #'hippie-expand
 [remap upcase-word]     #'upcase-dwim
 [remap downcase-word]   #'downcase-dwim
 [remap capitalize-word] #'capitalize-dwim
 [remap zap-to-char]     #'zap-up-to-char)

;; credit: yorickvP on Github
;; wl-copy integration for Wayland clipboard(need wl-clipboard package)
(defconst my/wayland-p
  (or (getenv "WAYLAND_DISPLAY")
      (string= (getenv "XDG_SESSION_TYPE") "wayland"))
  "Cached Wayland detection.")

(defvar wl-copy-process nil
  "Live wl-copy process, or nil when the clipboard is empty.")

(defun my/wayland-clipboard-setup ()
  "Set up Wayland clipboard interop using `wl-copy'/`wl-paste'."
  (when-let* ((wl-copy-exe  (executable-find "wl-copy"))
              (wl-paste-exe (executable-find "wl-paste")))
    (defun wl-copy (text)
      (when (process-live-p wl-copy-process)
        (kill-process wl-copy-process))
      (setq wl-copy-process
            (make-process :name "wl-copy" :buffer nil
                          :command `(,wl-copy-exe "-f" "-n")
                          :connection-type 'pipe
                          :coding 'utf-8-unix :noquery t))
      (process-send-string wl-copy-process text)
      (process-send-eof    wl-copy-process))
    (defun wl-paste ()
      (unless (and wl-copy-process (process-live-p wl-copy-process))
        (with-work-buffer
          (when (zerop (call-process wl-paste-exe nil t nil "-n"))
            (let ((s (string-trim-right (buffer-string) "[\r\n]+")))
              (unless (string-empty-p s) s))))))
    (add-hook 'kill-emacs-hook
              (lambda ()
                (when (process-live-p wl-copy-process)
                  (kill-process wl-copy-process)
                  (setq wl-copy-process nil))))
    (setq interprogram-cut-function   #'wl-copy
          interprogram-paste-function #'wl-paste)))

(when my/wayland-p
  (add-hook 'doom-first-input-hook
            (lambda () (run-with-idle-timer 1 nil #'my/wayland-clipboard-setup))))

(after! info
  (set-popup-rules! '(("^\\*info\\*" :size 82 :side right :select t :quit t))))

(after! man
  (set-popup-rules! '(("^\\*\\(?:Wo\\)?Man " :size 82 :side right :select t :quit t))))

(after! avy
  (setq avy-all-windows 'all-frames
        avy-all-windows-alt nil
        avy-keys '(?a ?r ?s ?t ?d ?h ?n ?e ?i ?o ?w ?f ?p ?l ?u ?y)))

(use-package! beginend
  :hook (doom-first-buffer . beginend-global-mode))

(after! calendar
  (setq calendar-location-name "Istanbul, Turkey"
        calendar-latitude 41.168602
        calendar-longitude 29.047024))

(use-package! google-c-style
  :hook ((c-mode-common . google-set-c-style)
         (c-mode-common . google-make-newline-indent)))

(after! compile
  (setq compilation-scroll-output            'first-error
        next-error-message-highlight         t
        compilation-always-kill              t      ; don't ask to kill prior compile
        compilation-ask-about-save           nil    ; auto-save dirty buffers
        compilation-max-output-line-length   nil))

(use-package! daemons
  :commands (daemons)
  :config
  (require 'evil-collection-daemons)
  (dolist (mode-map '(daemons-mode-map daemons-output-mode-map))
    (evil-collection-define-key '(normal visual) mode-map
      "e" 'daemons-enable-at-point
      "d" 'daemons-disable-at-point
      "u" 'daemons-systemd-toggle-user)))

(after! tramp
  (setq tramp-verbose                                1
        remote-file-name-inhibit-locks               t
        remote-file-name-inhibit-cache               60
        tramp-default-method                         "ssh"
        tramp-completion-use-cache                   t))

(load! "+dired")

(after! eglot
  ;; jsonrpc--log-event is called on every LSP message; with the events buffer
  ;; already disabled (size 0) there is nothing useful left for it to do.
  (advice-add 'jsonrpc--log-event :override #'ignore)

  (setq eglot-autoshutdown      t
        eglot-sync-connect      nil
        eglot-report-progress   nil
        eglot-extend-to-xref    t
        jsonrpc-default-request-timeout 30)

  (let ((nil-lsp '("nil" "--stdio" :initializationOptions
                   (:nil (:nix (:flake (:autoArchive t)))))))
    (set-eglot-client! 'nix-mode    nil-lsp)
    (set-eglot-client! 'nix-ts-mode nil-lsp)))

;; Doom already loads `eldoc`; this one extra line saves a redisplay path:
(after! eldoc
  (setq eldoc-idle-delay 0.4
        eldoc-echo-area-use-multiline-p nil
        eldoc-echo-area-display-truncation-message nil))

(after! embark
  (setq prefix-help-command #'embark-prefix-help-command))

(setq marginalia-align-offset 2)

(after! vertico-multiform
  (add-to-list 'vertico-multiform-categories '(embark-keybinding grid)))

(when (modulep! :completion vertico)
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
          consult-async-input-debounce 0.1
          consult-async-input-throttle 0.15
          ;; consult-async-min-input 1
          )))

(use-package!
    exercism :commands (exercism)
    :init
    (map! (:leader :desc "Exercism" :n "o x" #'exercism))
    :config
    (setq exercism-directory "~/Projects/exercism"))

(after! evil
  (setq
   evil-vsplit-window-right t  ; Switch to the new window after splitting
   evil-split-window-below t))

(load! "+ui")

;; (after! expand-region
;;   (define-key evil-visual-state-map (kbd "v") 'er/expand-region))

;; expand-region, tree-sitter edition
(use-package! expreg
  :defer t
  :init
  (after! evil
    (define-key evil-visual-state-map (kbd "v") #'expreg-expand)
    (define-key evil-visual-state-map (kbd "V") #'expreg-contract)))

(after! indent-bars
  (setq
   indent-bars-treesit-support         t    ; faster + more accurate with ts modes
   indent-bars-color                   '(highlight :face-bg t :blend 0.15)
   indent-bars-color-by-depth          '(:regexp "outline-\\([0-9]+\\)" :blend 1)
   indent-bars-highlight-current-depth '(:blend 0.5)
   indent-bars-starting-column         nil
   indent-bars-width-frac              0.1))

(use-package! journalctl-mode :commands (journalctl))

(use-package! ll-debug
  :commands (ll-debug-comment-region-or-line ll-debug-copy-and-comment-region-or-line ll-debug-insert ll-debug-mode
                                             ll-debug-revert ll-debug-toggle-comment-region-or-line
                                             ll-debug-uncomment-region-or-line)
  :config
  (setcdr (assq 'c++-mode ll-debug-statement-alist)
          (cdr (assq 'c-mode ll-debug-statement-alist))))

(after! go-ts-mode
  (setq-hook! 'go-ts-mode-hook
    eglot-workspace-configuration
    '(:gopls (:staticcheck t))))

;; https://stackoverflow.com/questions/730751/hiding-m-in-emacs
(defvar acml/hide-dos-eol--table
  (let ((tbl (make-display-table)))
    (aset tbl ?\^M [])
    tbl)
  "Shared display table that hides ^M characters.")

(defun acml/hide-dos-eol ()
  "Do not show ^M in files containing mixed UNIX and DOS line endings."
  (interactive)
  (setq buffer-display-table acml/hide-dos-eol--table))

;; https://newbedev.com/how-do-i-display-ansi-color-codes-in-emacs-for-any-mode
(defun acml/ansi-color ()
  "Color the ANSI escape sequences in the active region or whole buffer.
Sequences start with an escape \033 (typically shown as \"^[\")
and end with \"m\", e.g. this is two sequences
  ^[[46;1mTEXT^[[0m
where the first sequence says to display TEXT as bold with
a cyan background and the second sequence turns it off.

This strips the ANSI escape sequences and if the buffer is saved,
the sequences will be lost."
  (interactive)
  (save-excursion
    (let ((ansi-color-context-region nil)
          (beg (if (use-region-p) (region-beginning) (point-min)))
          (end (if (use-region-p) (region-end) (point-max))))
      (if buffer-read-only
          (let ((inhibit-read-only t) (modified (buffer-modified-p)))
            (ansi-color-apply-on-region beg end t)
            (set-buffer-modified-p modified))
        (ansi-color-apply-on-region beg end t)))))

(defvar-local acml/log-mode--colorized-to nil
  "Buffer position up to which ANSI colors have been applied.")

(defvar-local acml/log-mode--colorize-timer nil
  "Idle timer used to colorize large log files in the background.")

(defcustom acml/log-eager-colorize-limit (* 2 1024 1024)
  "Files larger than this are colorized incrementally during idle time."
  :type 'integer
  :group 'acml/log-mode)

(defcustom acml/log-colorize-chunk-size (* 256 1024)
  "Bytes to colorize per idle cycle for large log files."
  :type 'integer
  :group 'acml/log-mode)

(defun acml/log-mode--colorize-chunk (buf)
  (when (buffer-live-p buf)
    (with-current-buffer buf
      (when (eq major-mode 'acml/log-mode)
        (when (timerp acml/log-mode--colorize-timer)
          (cancel-timer acml/log-mode--colorize-timer)
          (setq acml/log-mode--colorize-timer nil))
        (let* ((start  (or acml/log-mode--colorized-to (point-min)))
               (target (min (+ start acml/log-colorize-chunk-size) (point-max)))
               (end    (save-excursion (goto-char target) (line-end-position)))
               (ansi-color-context-region nil)
               (inhibit-modification-hooks t)   ; <- big win
               (inhibit-point-motion-hooks t)
               (buffer-undo-list t))            ; no undo for cosmetics
          (when (< start end)
            (ansi-color-apply-on-region start end t)
            (setq acml/log-mode--colorized-to end))
          (when (< end (point-max))
            (setq acml/log-mode--colorize-timer
                  (run-with-idle-timer 0.1 nil
                                       #'acml/log-mode--colorize-chunk buf))))))))

(defun acml/ansi-color-tail ()
  "Colorize only newly appended content since last call."
  (let* ((prev (or acml/log-mode--colorized-to 0))
         (beg  (if (> prev (point-max)) (point-min) prev))
         (ansi-color-context-region nil))
    (ansi-color-apply-on-region beg (point-max) t)
    (setq acml/log-mode--colorized-to (point-max))))

(define-derived-mode acml/log-mode fundamental-mode "Log"
  "Major mode for log files: strips DOS line endings and colorizes ANSI escapes."
  (acml/hide-dos-eol)
  (setq-local acml/log-mode--colorized-to (point-min)
              auto-revert-verbose          nil)
  (cond
   ((< (buffer-size) acml/log-eager-colorize-limit)
    (acml/ansi-color)
    (setq-local acml/log-mode--colorized-to (point-max)))
   (t
    (acml/log-mode--colorize-chunk (current-buffer))))
  (add-hook 'after-revert-hook #'acml/ansi-color-tail nil t)
  (add-hook 'kill-buffer-hook
            (lambda () (when (timerp acml/log-mode--colorize-timer)
                         (cancel-timer acml/log-mode--colorize-timer)))
            nil t)
  ;; Only tail huge, recently-modified logs; not arbitrary `.log` artifacts.
  (when (and buffer-file-name
             (not (file-remote-p buffer-file-name))
             (> (buffer-size) (* 1 1024 1024)))
    (let ((mtime (file-attribute-modification-time
                  (file-attributes buffer-file-name))))
      (when (and mtime (< (float-time (time-since mtime)) 3600))
        (auto-revert-tail-mode 1)))))
(add-to-list 'auto-mode-alist '("\\.log\\'" . acml/log-mode))

(load! "+magit")

(add-hook! '(org-mode-hook LaTeX-mode-hook markdown-mode-hook
             gfm-mode-hook Info-mode-hook)
  (defun my/mixed-pitch-on ()
    (my/run-idle-in-buffer! 0.4 (mixed-pitch-mode 1))))

;; (add-hook! markdown-mode
;;   (add-hook! before-save :local #'markdown-toc-refresh-toc))

(use-package! markdown-ts-mode
  :ensure nil
  :mode ("\\.md\\'" "\\.mdx\\'" "\\.markdown\\'")
  :config
  (require 'markdown-ts-mode-x))

(add-hook! markdown-ts-mode
  (add-hook! before-save :local #'markdown-toc-refresh-toc))

(use-package! obvious
  :commands (obvious-mode)
  :init
  (map! (:leader :desc "Obvious (Toggle Comments)" :n "t o" #'obvious-mode)))

(use-package! surveyor
  :commands (surveyor surveyor-defun surveyor-file)
  :init
  (evil-set-initial-state 'surveyor-diagram-mode 'normal)
  (set-popup-rules! '(("^\\*surveyor" :size 82 :side right :select t :quit t)))
  (map! (:leader :desc "Generate diagram" :n "o g" #'surveyor))
  :config
  ;; Keyboard keys → intercept map (beats evil-snipe's s/S).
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

(use-package! deft
  :commands (deft)
  :config
  (setq deft-recursive t
        deft-use-filter-string-for-filename t
        deft-default-extension "org"
        deft-directory (or (bound-and-true-p org-roam-directory) org-directory)))

;; If you use `org' and don't want your org files in the default location below,
;; change `org-directory'. It must be set before org loads!
(setq org-directory (expand-file-name "~/Documents/org/")
      org-agenda-files (list org-directory
                             (expand-file-name "~/Documents/worg/")))

(after! org
  (setq org-ellipsis (if (and my/gui-init-p (my/nerd-glyphs-p)) " " nil)
        org-hide-emphasis-markers t
        org-latex-pdf-process '("tectonic -X compile --outdir=%o -Z shell-escape -Z continue-on-errors %f")
        org-startup-folded 'show2levels
        org-startup-with-inline-images nil)

  (defvar-local my/--org-images-scanned nil)

  (defun my/--org-images-scan ()
    (when (and (derived-mode-p 'org-mode)
               (not my/--org-images-scanned)
               (not (file-remote-p default-directory)))
      (setq my/--org-images-scanned t)
      (save-restriction
        (widen)
        (save-excursion
          (goto-char (point-min))
          (when (re-search-forward
                 "\\[\\[\\(?:file:\\)?[^]]+\\.\\(?:png\\|jpe?g\\|svg\\|gif\\|webp\\)"
                 (min (point-max) (+ (point-min) 8192)) t)
            (org-display-inline-images))))))

  (defun my/org-images-h ()
    (my/run-idle-in-buffer! 0.3 (my/--org-images-scan)))

  (add-hook 'org-mode-hook #'my/org-images-h)
  (add-to-list 'org-modules 'org-habit))

(after! org-agenda
  (org-load-modules-maybe t))

(use-package! org-block-capf
  :defer t
  :init
  (add-hook 'org-mode-hook
            (defun my/org-block-capf-maybe ()
              (my/run-idle-in-buffer! 0.5
                (org-block-capf-add-to-completion-at-point-functions)))))

(use-package! org-glossary
  :commands (org-glossary-mode org-glossary-insert-term-definition)
  :init
  (map! :map org-mode-map
        :localleader
        :desc "Glossary mode" "G" #'org-glossary-mode))

(defvar-local my/org-roam--sync-timer nil
  "Timer handle for the debounced DB sync.")

(defun my/org-roam-schedule-db-sync ()
  "Cancel any pending sync; schedule a fresh one 2 s from now."
  (when (timerp my/org-roam--sync-timer)
    (cancel-timer my/org-roam--sync-timer))
  (let ((file (buffer-file-name)))
    (setq my/org-roam--sync-timer
          (run-with-idle-timer
           2 nil (lambda () (org-roam-db-update-file file))))))

(after! org-roam
  (setq org-roam-db-update-on-save nil)
  (defun my/org-roam-enable-save-hook ()
    (add-hook 'after-save-hook #'my/org-roam-schedule-db-sync nil :local))
  (add-hook 'org-roam-find-file-hook #'my/org-roam-enable-save-hook))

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

(defun my/workspaces-switch-project (project-directory)
  (dired project-directory))

(setq +workspaces-switch-project-function #'my/workspaces-switch-project)

(defadvice! my/envrc-global-mode--ignore-dead-a (fn &rest args)
  "Tolerate a transient dead buffer during first project open.
=dired-noselect' runs =doom-first-file-hook' mid-creation, so the
globalized mode's buffer walk can select an already-killed dirvish
buffer.  Buffers still get envrc via =envrc-mode' when visited."
  :around #'envrc-global-mode
  (condition-case err
      (apply fn args)
    (error
     (unless (equal (cadr err) "Selecting deleted buffer")
       (signal (car err) (cdr err))))))

(map! :when (modulep! :ui workspaces)
      :map doom-leader-workspace-map
      :desc "Swap Left"  "<" #'+workspace/swap-left
      :desc "Swap Right" ">" #'+workspace/swap-right)

(after! proced
  (setq proced-enable-color-flag t
        proced-tree-flag t
        proced-auto-update-flag 'visible
        proced-auto-update-interval 2
        proced-descend t))

(after! projectile
  (setq ;; projectile-switch-project-action 'projectile-dired
   projectile-project-root-functions '(projectile-root-local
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
   'acml/exercism-lua '(".exercism" ".busted" "HELP.md" "README.md")
   :project-file '("?*.lua")
   :test "busted -v"
   :test-suffix "_spec"))

(use-package! rainbow-mode
  :hook
  ((css-mode scss-mode sass-mode less-css-mode web-mode conf-mode) . rainbow-mode))

;; Load during idle time what would otherwise stall the first `find-file'.
(doom-load-packages-incrementally
 '(browse-url ffap dired dired-aux package package-lint envrc eglot))

(use-package! scopeline
  :defer t
  :commands (scopeline-mode)
  :init
  (defun my/scopeline-maybe ()
    "Enable `scopeline-mode' only in small, local tree-sitter buffers."
    (when (and (string-suffix-p "-ts-mode" (symbol-name major-mode))
               (not (file-remote-p default-directory))
               (< (buffer-size) 250000))   ; 250 KB
      (scopeline-mode 1)))
  (add-hook 'doom-first-file-hook
            (lambda ()
              (add-hook 'prog-mode-hook #'my/scopeline-maybe))))

(map!
 (:leader
  :desc "Project sidebar" :n "0" #'treemacs-select-window))

(setq +treemacs-git-mode 'deferred)

(after! treemacs
  (setq treemacs-position                       'right
        treemacs-recenter-after-file-follow     'on-distance
        treemacs-recenter-after-project-expand  'on-distance
        treemacs-width                          40
        treemacs-follow-after-init              t)

  (treemacs-define-RET-action 'file-node-open   #'treemacs-visit-node-in-most-recently-used-window)
  (treemacs-define-RET-action 'file-node-closed #'treemacs-visit-node-in-most-recently-used-window)

  (defvar treemacs-file-ignore-regexp nil
    "Single combined regex from `treemacs-file-ignore-globs'.")

  (setq treemacs-file-ignore-globs
        '("*/_minted-*" "*/.auctex-auto" "*/_region_.log" "*/_region_.tex"))

  (defun treemacs-file-ignore-generate-regexps ()
    (setq treemacs-file-ignore-regexp
          (when treemacs-file-ignore-globs
            (mapconcat #'dired-glob-regexp
                       treemacs-file-ignore-globs "\\|"))))
  (treemacs-file-ignore-generate-regexps)

  (defun treemacs-ignore-filter (file full-path)
    (or (member (file-name-extension file) treemacs-file-ignore-extensions)
        (and treemacs-file-ignore-regexp
             (string-match-p treemacs-file-ignore-regexp full-path))))

  (add-to-list 'treemacs-ignored-file-predicates #'treemacs-ignore-filter)

  (setq treemacs-file-ignore-extensions
        '("o" "psd" "aux" "ptc" "fdb_latexmk" "fls" "synctex.gz" "toc"
          "glg" "glo" "gls" "glsdefs" "ist" "acn" "acr" "alg" "mw" "pdfa.xmpi"))

  (run-with-idle-timer
   1 nil
   (lambda ()
     (treemacs-follow-mode)
     (treemacs-filewatch-mode))))

(load! "speedbar-config")

(use-package! turkish :commands (turkish-mode))

(defconst my/terminal-buffer-face '(:family "IosevkaTerm Nerd Font")
  "Cached buffer-face for terminal-style buffers.")

(add-hook! 'ghostel-mode-hook
  (defun my/setup-terminal-font ()
    (setq-local buffer-face-mode-face my/terminal-buffer-face)
    (buffer-face-mode t)))

(after! which-key
  (setq which-key-allow-multiple-replacements t
        which-key-idle-delay                  0.3
        which-key-idle-secondary-delay        0.05)
  (dolist (r '((("\\(.*\\)1" . "winum-select-window-1") . ("\\11..9" . "Switch to window 1..9")) ; rename winum-select-window-1 entry to 1..9
               ((nil . "winum-select-window-[2-9]") . t)                                         ; hide winum-select-window-[2-9] entries
               (("" . "\\`+?evil[-:]?\\(?:a-\\)?\\(.*\\)") . (nil . "\\1"))
               (("\\`g s" . "\\`evilem--?motion-\\(.*\\)") . (nil . "\\1"))
               ;; (("" . "\\`+?Magit\\(.*\\)") . (nil . "\\1"))
               ))
    (add-to-list 'which-key-replacement-alist r)))

;; text mode directory tree
(after! ztree
  (setq ztree-diff-additional-options '("-w")
        ztree-draw-unicode-lines t
        ztree-show-number-of-children t))

(use-package! emureader
  :unless my/macos-p
  :mode (("\\.pdf\\'" . emureader-mode)
         ("\\.epub\\'" . emureader-mode)
         ("\\.mobi\\'" . emureader-mode)
         ("\\.fb2\\'" . emureader-mode)
         ("\\.xps\\'" . emureader-mode)
         ("\\.cbz\\'" . emureader-mode)
         ("\\.odt\\'" . emureader-mode)
         ("\\.docx\\'" . emureader-mode)
         ("\\.pptx\\'" . emureader-mode)
         ("\\.xlsx\\'" . emureader-mode))
  :config
  ;; Use evil keybindings in emureader-mode
  (evil-set-initial-state 'emureader-mode 'normal)

  ;; Evil-friendly navigation (package defaults: n/p for pages, H/W for fit)
  (map! :map emureader-mode-map
        :n "j" #'emureader-scroll-down-or-next-page
        :n "k" #'emureader-scroll-up-or-prev-page
        :n "h" #'emureader-scroll-left
        :n "l" #'emureader-scroll-right
        :n "gg" #'emureader-first-page
        :n "G" #'emureader-last-page
        :n "+" #'emureader-enlarge-size
        :n "-" #'emureader-shrink-size
        :n "0" #'emureader-reset-size
        :n "W" #'emureader-fit-to-width
        :n "H" #'emureader-fit-to-height
        :n ":" #'emureader-goto-page
        :n "q" #'quit-window
        :n "Q" #'emureader-close-doc))

;; WSL specific setting
(when my/wsl-p
  (defun acml-set-keyboard ()
    (interactive)
    (start-process "" nil "setxkbmap" "us" "-variant" "colemak"))
  (add-hook 'doom-after-init-hook
            (lambda ()
              (let ((cmd-exe "/mnt/c/Windows/System32/cmd.exe"))
                (when (file-exists-p cmd-exe)
                  (setq browse-url-generic-program  cmd-exe
                        browse-url-generic-args     '("/c" "start")
                        browse-url-browser-function 'browse-url-generic
                        search-web-default-browser  'browse-url-generic)))
              (when my/gui-init-p
                (map! "<f9>" #'acml-set-keyboard)
                (acml-set-keyboard)))))

(define-key key-translation-map (kbd "<f6>") (kbd "C-p"))
(define-key key-translation-map (kbd "<f7>") (kbd "C-n"))

(map! "<f5>"   #'projectile-run-project
      ;; "<f6>"   #'previous-error
      ;; "<f7>"   #'next-error
      "<S-f8>" #'projectile-compile-project
      "<f8>"   #'projectile-repeat-last-command)
;; (map! "<f9>" #'acml-set-keyboard)

(load! "+ai")

(use-package! gt
  :defer t
  :init
  (map! :leader :desc "Translate" :n "o c" #'gt-translate)
  :config
  (setopt gt-langs '(de en tr)
          gt-buffer-render-follow-p t
          gt-default-translator (gt-translator
                                 :taker   (gt-taker :text 'buffer :pick 'paragraph)
                                 :engines (list (gt-bing-engine))
                                 :render  (gt-buffer-render))))

(after! (gt evil)
  (add-hook 'gt-buffer-render-init-hook
            (lambda ()
              (toggle-truncate-lines -1)
              (evil-define-key '(normal visual insert emacs) gt-buffer-render-local-map
                "q" #'kill-buffer-and-window))))

;; Source - https://stackoverflow.com/a/14454756
;; Posted by PascalVKooten, modified by community. See post 'Timeline' for change history
;; Retrieved 2026-02-18, License - CC BY-SA 3.0
(defun highlight-or-dehighlight-line ()
  (interactive)
  (let ((beg (line-beginning-position))
        (end (1+ (line-end-position))))
    (if (seq-find (lambda (o) (overlay-get o 'line-highlight-overlay-marker))
                  (overlays-in beg end))
        (remove-overlays beg end 'line-highlight-overlay-marker t)  ; targeted!
      (let ((ov (make-overlay beg end)))
        (overlay-put ov 'face 'highlight)
        (overlay-put ov 'line-highlight-overlay-marker t)))))
(map! "<f12>" #'highlight-or-dehighlight-line)

(defun my/breadcrumb-maybe ()
  (when (and (not (file-remote-p default-directory))
             (< (buffer-size) (* 512 1024)))
    (breadcrumb-local-mode 1)))

(use-package! breadcrumb
  :defer t
  :when (modulep! :tools lsp +eglot)
  :hook (prog-mode . my/breadcrumb-maybe)
  :config
  (after! nerd-icons
    (defvar-local my/breadcrumb-icon-cache nil)

    (defun my/breadcrumb--invalidate-icon-cache (&rest _)
      (setq my/breadcrumb-icon-cache nil))

    (add-hook 'after-revert-hook                #'my/breadcrumb--invalidate-icon-cache)
    (add-hook 'after-set-visited-file-name-hook #'my/breadcrumb--invalidate-icon-cache)

    (advice-add #'breadcrumb-project-crumbs :override
                (lambda ()
                  (or my/breadcrumb-icon-cache
                      (setq my/breadcrumb-icon-cache
                            (if (display-graphic-p)
                                (concat " "
                                        (if buffer-file-name
                                            (nerd-icons-icon-for-file buffer-file-name)
                                          (nerd-icons-icon-for-mode major-mode)))
                              "")))))
    (advice-add #'breadcrumb--format-ipath-node :around
                (lambda (og p more &rest r)
                  (let ((string (apply og p more r)))
                    (if (not more)
                        (propertize
                         (concat (nerd-icons-codicon
                                  "nf-cod-symbol_field"
                                  :face 'breadcrumb-imenu-leaf-face)
                                 " " string)
                         'breadcrumb-dont-shorten t
                         'breadcrumb-with-icon t)
                      (if (functionp 'nerd-icons-corfu--get-by-kind)
                          (propertize
                           (concat (nerd-icons-corfu--get-by-kind (intern (downcase string)) nil)
                                   " " string)
                           'breadcrumb-with-icon t)
                        string)))))
    (advice-add #'breadcrumb--summarize :override
                (lambda (crumbs cutoff separator)
                  (let ((rcrumbs
                         (cl-loop
                          for available = (- cutoff used)
                          for (c . more) on (reverse crumbs)
                          for seplen = (if more (length separator) 0)
                          for shorten-p = (unless (get-text-property 0 'breadcrumb-dont-shorten c)
                                            (> (+ (length c) seplen) available))
                          for toadd = (if shorten-p
                                          (if (get-text-property 0 'breadcrumb-with-icon c)
                                              (substring c 0 3)
                                            (substring c 0 1))
                                        c)
                          sum (+ (length toadd) seplen) into used
                          collect toadd)))
                    (string-join (reverse rcrumbs) separator)))))
  (add-hook 'doom-load-theme-hook #'my/breadcrumb--invalidate-icon-cache))

;; TUI prettification
(defvar my/--tui-glyphs-done nil)

(defun my/tui-glyph-setup (&optional frame)
  (unless (or my/--tui-glyphs-done (display-graphic-p frame))
    (setq my/--tui-glyphs-done t)
    (when (version<= "31" emacs-version)
      (standard-display-unicode-special-glyphs))
    (set-display-table-slot standard-display-table 5 ?│)
    (set-display-table-slot standard-display-table 'box-down-right (make-glyph-code #x256d))
    (set-display-table-slot standard-display-table 'box-down-left  (make-glyph-code #x256e))
    (set-display-table-slot standard-display-table 'box-up-right   (make-glyph-code #x2570))
    (set-display-table-slot standard-display-table 'box-up-left    (make-glyph-code #x256f))))

(if (daemonp)
    (add-hook 'server-after-make-frame-hook #'my/tui-glyph-setup)
  (my/tui-glyph-setup))

(add-hook 'doom-after-init-hook
          (defun my/input-setup-h ()
            (remove-hook 'doom-after-init-hook #'my/input-setup-h)
            (if (display-graphic-p)
                (when (fboundp 'pixel-scroll-precision-mode)
                  (pixel-scroll-precision-mode 1))
              (unless xterm-mouse-mode (xterm-mouse-mode 1))
              (setq xterm-update-cursor t))))

(when (>= emacs-major-version 28)
  (setq read-extended-command-predicate #'command-completion-default-include-p))

(add-hook 'doom-after-init-hook
          (defun my/load-host-config-h ()
            (let ((file-name-handler-alist nil)
                  (gc-cons-threshold most-positive-fixnum)
                  (inhibit-message t))
              ;; Load a file with the same name as the computer’s name. Just keep on going if
              ;; the requisite file isn't there.
              (load! my/host             nil t)
              (when my/work-host-p
                (load! "work" nil t))
              ;; Load a file with the name of the OS type ("gnu/linux" → "linux")
              (load! my/system-type-name nil t))))
