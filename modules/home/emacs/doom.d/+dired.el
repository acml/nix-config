;;; $DOOMDIR/+dired.el --- Dired and Dirvish -*- lexical-binding: t; -*-

(after! dired
  (require 'dired-x)
  ;; To display annotations automatically, press `C-x M-o` in a Dired buffer.
  (unless (string-match-p "--time-style" dired-listing-switches)
    (setq dired-listing-switches
          (concat dired-listing-switches " --time-style=long-iso"))))

(use-package! dired-auto-readme
  :commands dired-auto-readme-mode
  :config (setq dired-auto-readme-separator "\n")
  :hook (dired-mode . my/dired-auto-readme-maybe))

(defvar-local my/dar--timer nil)

(defvar my/--readme-cache (make-hash-table :test 'equal)
  "Per-directory cache: dir -> (mtime . has-readme-p).")

(defconst my/readme-candidates-re
  (concat "\\`" (regexp-opt
                 '("README.org" "README.md" "README" "README.txt"
                   "Readme.md" "readme.md" "README.markdown"
                   "README.rst" "README.adoc"))
          "\\'"))

(defun my/--readme-here-p ()
  (let* ((dir   default-directory)
         (mtime (file-attribute-modification-time (file-attributes dir)))
         (hit   (gethash dir my/--readme-cache)))
    (if (and hit (equal (car hit) mtime))
        (cdr hit)
      (let ((found (and (ignore-errors
                          (directory-files dir nil my/readme-candidates-re t 1))
                        t)))
        (my/cache-cap! my/--readme-cache 256)
        (puthash dir (cons mtime found) my/--readme-cache)
        found))))

(defun my/dar--cancel-timer ()
  "Cancel pending dired-auto-readme idle timer (buffer-local)."
  (when (timerp my/dar--timer)
    (cancel-timer my/dar--timer)
    (setq my/dar--timer nil)))

(defun my/dired-auto-readme-maybe ()
  "Enable `dired-auto-readme-mode' on idle if a local README exists."
  (unless (or (file-remote-p default-directory)
              (and (fboundp 'dirvish-side-session-visible-p)
                   (eq (dirvish-side-session-visible-p) (selected-window))))
    (my/dar--cancel-timer)
    (let ((buf (current-buffer)))
      (setq my/dar--timer
            (run-with-idle-timer
             0.2 nil
             (lambda ()
               (when (buffer-live-p buf)
                 (with-current-buffer buf
                   (when (and (derived-mode-p 'dired-mode)
                              (get-buffer-window buf 'visible)
                              (my/--readme-here-p))
                     (dired-auto-readme-mode 1))))))))
    (add-hook 'kill-buffer-hook #'my/dar--cancel-timer nil t)))

(use-package! page-break-lines
  :hook (dired-auto-readme-mode . page-break-lines-mode))

;; https://github.com/zsxh/emacs.d/blob/master/lisp/init-dired.el
(after! dirvish
  (defadvice! acml/dirvish-subtree-toggle (fn &rest args)
    :around #'dirvish-subtree-toggle (save-excursion (apply fn args)))
  ;; Dirvish replaces the mode line, hiding the usual compilation indicator.
  ;; It resolves the `compiling' segment below to `dirvish-compiling-ml'.
  (defun dirvish-compiling-ml ()
    "Indicate a running compilation, like `doom-modeline' does."
    (when (bound-and-true-p compilation-in-progress)
      (propertize "[Compiling] "
                  'face 'warning
                  'help-echo "Compiling; mouse-2: Goto Buffer"
                  'mouse-face 'mode-line-highlight
                  'local-map (make-mode-line-mouse-map
                              'mouse-2 #'compilation-goto-in-progress-buffer))))
  (setq dirvish-mode-line-format '(:left (sort file-time symlink)
                                   :right (compiling omit yank index)))
  (setq dirvish-attributes (append
                            ;; The order of these attributes is insignificant, they are always
                            ;; displayed in the same position.
                            '(vc-state subtree-state nerd-icons collapse)
                            ;; Other attributes are displayed in the order they appear in this list.
                            ;; '(git-msg file-modes file-time file-size)
                            '(file-size))
        dirvish-side-attributes '(vc-state nerd-icons collapse ;; file-size
                                  )
        dirvish-header-line-format '(:left (path) :right (free-space))
        dirvish-hide-details '(dired dirvish dirvish-side)
        dirvish-hide-cursor '(dired dirvish dirvish-side)
        dirvish-path-separators (list (format "  %s " (nerd-icons-codicon "nf-cod-home"))
                                      (format "  %s " (nerd-icons-codicon "nf-cod-root_folder"))
                                      (format " %s " (nerd-icons-faicon "nf-fa-angle_right")))
        dirvish-quick-access-entries '(("h" "~/"                          "Home")
                                       ("b" "~/Documents/"                "Documents")
                                       ("d" "~/Downloads/"                "Downloads")
                                       ("m" "/mnt/"                       "Drives")
                                       ("n" "~/.nix-config/"              "Nix")
                                       ("p" "~/Projects/"                 "Projects")
                                       ("t" "~/.local/share/Trash/files/" "TrashCan")
                                       ("w" "~/Work/"                     "Work"))
        dirvish-subtree-prefix "  "
        dirvish-subtree-state-style 'nerd
        dirvish-window-fringe 8)
  ;; (dirvish-peek-mode)
  (advice-add #'dirvish-side :before
              (defun my/dirvish-side-follow-bootstrap (&rest _)
                (advice-remove #'dirvish-side #'my/dirvish-side-follow-bootstrap)
                (dirvish-side-follow-mode +1))))

(after! dirvish-side
  (setq dirvish-side-display-alist
        '((side . right) (slot . -1))))

;; The fringe can't show font glyphs, so replace diff-hl's !, ? and i in Dired
;; with bitmaps drawn after the nf-oct-diff_* icons.  They are 9px wide to fill
;; the left fringe, which Dirvish makes `dirvish-window-fringe' + 1 wide.
(after! diff-hl-dired
  (define-fringe-bitmap 'my/vc-insert
    [#b111111111
     #b100000001
     #b100010001
     #b100010001
     #b101111101
     #b100010001
     #b100010001
     #b100000001
     #b111111111] nil 9)
  (define-fringe-bitmap 'my/vc-delete
    [#b111111111
     #b100000001
     #b100000001
     #b100000001
     #b101111101
     #b100000001
     #b100000001
     #b100000001
     #b111111111] nil 9)
  (define-fringe-bitmap 'my/vc-change
    [#b111111111
     #b100000001
     #b100000001
     #b100111001
     #b100111001
     #b100111001
     #b100000001
     #b100000001
     #b111111111] nil 9)
  (define-fringe-bitmap 'my/vc-ignored
    [#b111111111
     #b100000001
     #b100000101
     #b100001001
     #b100010001
     #b100100001
     #b101000001
     #b100000001
     #b111111111] nil 9)
  (define-fringe-bitmap 'my/vc-unknown
    [#b001111100
     #b010000010
     #b100111001
     #b100001001
     #b100010001
     #b100000001
     #b100010001
     #b010000010
     #b001111100] nil 9)
  (defun my/diff-hl-dired-bitmap (type _pos)
    "Return the fringe bitmap for a file whose VC status is TYPE."
    (intern (format "my/vc-%s" type)))
  (setq diff-hl-dired-fringe-bmp-function #'my/diff-hl-dired-bitmap)
  (custom-set-faces!
    '(diff-hl-dired-insert :inherit default)
    '(diff-hl-dired-delete :inherit default)
    '(diff-hl-dired-change :inherit default)))

;; diff-hl only looks at a directory when it is first listed, so files in
;; expanded Dirvish subtrees get no status.  Query each expanded directory on
;; its own, as if it had been visited; that also covers nested repositories.
(after! diff-hl-dired
  (defvar-local my/diff-hl-dired--base nil
    "Last (FILE . TYPE) alist diff-hl computed for this Dired buffer.")
  (defvar-local my/diff-hl-dired--subtrees nil
    "Alist of (DIR . ((FILE . TYPE)...)) for expanded subtrees.")

  (defun my/diff-hl-dired--subtree-dirs ()
    "Return the directories currently expanded in this buffer."
    (cl-loop for ov in (bound-and-true-p dirvish-subtree--overlays)
             when (overlay-buffer ov)
             collect (file-name-as-directory
                      (overlay-get ov 'dired-subtree-name))))

  (defadvice! my/diff-hl-dired-highlight-subtrees-a (fn alist)
    "Also highlight the files in expanded subtrees."
    :around #'diff-hl-dired-highlight-items
    (setq my/diff-hl-dired--base alist)
    (let ((dirs (my/diff-hl-dired--subtree-dirs))
          (seen (make-hash-table :test #'equal)))
      (setq my/diff-hl-dired--subtrees
            (cl-remove-if-not (lambda (s) (member (car s) dirs))
                              my/diff-hl-dired--subtrees))
      (funcall fn (cl-loop for pair in (append (mapcan (lambda (s) (copy-sequence (cdr s)))
                                                       my/diff-hl-dired--subtrees)
                                               alist)
                           for file = (expand-file-name (car pair))
                           unless (gethash file seen)
                           collect pair and do (puthash file t seen)))))

  (defun my/diff-hl-dired--child-types (dir entries)
    "Return an alist of DIR's children and their types from VC ENTRIES."
    (let ((types (make-hash-table :test #'equal)))
      (pcase-dolist (`(,file ,state . ,_) entries)
        (when-let* ((type (plist-get '( edited change added insert removed delete
                                        unregistered unknown ignored ignored)
                                     state))
                    (child (concat dir (car (split-string file "/"))))
                    (old (gethash child types 'ignored)))
          (puthash child
                   (cond ((eq old 'ignored) type)
                         ((memq type (list old 'ignored)) old)
                         (t 'change))
                   types)))
      (cl-loop for file being the hash-keys of types using (hash-values type)
               collect (cons file type))))

  (defun my/diff-hl-dired--show-subtree (dir types)
    "Record TYPES as the status of expanded subtree DIR and redraw the icons."
    (setf (alist-get (file-name-as-directory dir) my/diff-hl-dired--subtrees
                     nil nil #'equal)
          types)
    (diff-hl-dired-highlight-items my/diff-hl-dired--base))

  (defun my/diff-hl-dired-update-subtree (dir)
    "Fetch and show the VC status of the files in expanded subtree DIR."
    (when-let* (((bound-and-true-p diff-hl-dired-mode))
                ((not (file-remote-p dir)))
                (dir (file-name-as-directory dir))
                (backend (ignore-errors (vc-responsible-backend dir)))
                ((not (memq backend diff-hl-dired-ignored-backends))))
      (let ((buffer (current-buffer))
            (files (and diff-hl-dired-extra-indicators
                        (cl-remove-if #'directory-name-p
                                      (file-name-all-completions "" dir))))
            all)
        (with-current-buffer (generate-new-buffer " *diff-hl-dired* subtree status")
          (setq default-directory dir)
          (setq-local vc-dir-process-output-limit nil)
          (let ((status-buffer (current-buffer)))
            (diff-hl-dired-status-files
             backend dir files
             (lambda (entries &optional more-to-come)
               (setq all (append all entries))
               (unless more-to-come
                 (when (buffer-live-p buffer)
                   (with-current-buffer buffer
                     (my/diff-hl-dired--show-subtree
                      dir (my/diff-hl-dired--child-types dir all))))
                 (kill-buffer status-buffer)))))))))

  (defadvice! my/diff-hl-dired-subtree-insert-a (&rest _)
    :after #'dirvish-subtree--insert
    (when-let* ((ov (car dirvish-subtree--overlays)))
      (my/diff-hl-dired-update-subtree (overlay-get ov 'dired-subtree-name))))

  (defadvice! my/diff-hl-dired-subtree-remove-a (&rest _)
    "Drop the icons of a subtree, which would otherwise end up on the next line."
    :before #'dirvish-subtree-remove
    (when-let* ((ov (dirvish-subtree--parent)))
      (diff-hl-remove-overlays (overlay-start ov) (overlay-end ov)))))

(use-package! dwim-shell-command
  :bind (([remap shell-command]               . dwim-shell-command)
         :map dired-mode-map
         ([remap dired-do-async-shell-command] . dwim-shell-command)
         ([remap dired-do-shell-command]       . dwim-shell-command)
         ([remap dired-smart-shell-command]    . dwim-shell-command))
  :config
  (add-transient-hook! 'dwim-shell-command
    (require 'dwim-shell-commands)))
