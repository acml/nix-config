;;; $DOOMDIR/+ui.el --- Appearance and themes -*- lexical-binding: t; -*-

;; :ui window-select settings, ignoring +numbers flag for now
(after! ace-window
  (custom-set-faces!
    '(aw-leading-char-face
      :foreground "white" :background "red"
      :weight bold :height 2.5 :box (:line-width 10 :color "red")))
  (setq aw-keys '(?a ?r ?s ?t ?d ?h ?n ?e ?i ?o ?w ?f ?p ?l ?u ?y)))

(after! modus-themes
  (setq modus-themes-bold-constructs t
        modus-themes-italic-constructs t
        modus-themes-mixed-fonts t
        modus-themes-variable-pitch-ui t
        modus-themes-to-toggle '(ef-eagle ef-dark)
        modus-themes-common-palette-overrides
        '((border-mode-line-active unspecified)
          (border-mode-line-inactive unspecified))))

;; Run Doom's C-SPC preview automatically in the Modus/Ef theme selectors, and
;; restore the previous theme if the prompt is aborted.
(when (modulep! :completion vertico)
  (after! modus-themes
    (defvar +modus-themes--original nil
      "Theme that was enabled when the theme selector opened.")

    ;; Keep the "Current" group on the original theme instead of the previewed one.
    (defadvice! +modus-themes-group-original-a (fn &rest args)
      :around #'modus-themes--group-themes
      (if +modus-themes--original
          (cl-letf (((symbol-function 'modus-themes-get-current-theme)
                     (lambda () +modus-themes--original)))
            (apply fn args))
        (apply fn args)))

    (defadvice! +modus-themes-auto-preview-a (fn &rest args)
      :around #'modus-themes-select-prompt
      (if (> (minibuffer-depth) 0)     ; the preview itself re-runs the selector
          (apply fn args)
        (let* ((original (car custom-enabled-themes))
               (+modus-themes--original original)
               previewed timer accepted)
          (unwind-protect
              (minibuffer-with-setup-hook
                  (lambda ()
                    (add-hook
                     'post-command-hook
                     (lambda ()
                       (let ((candidate (vertico--candidate)))
                         (unless (equal candidate previewed)
                           (setq previewed candidate)
                           (when timer (cancel-timer timer))
                           (setq timer
                                 (run-with-idle-timer
                                  0.2 nil
                                  (lambda ()
                                    (when-let* ((window (active-minibuffer-window)))
                                      (with-selected-window window
                                        (+vertico/embark-preview)))))))))
                     ;; Run after Vertico has updated the candidate.
                     90 t))
                (prog1 (apply fn args)
                  (setq accepted t)))
            (when timer (cancel-timer timer))
            (unless accepted
              (if original
                  (modus-themes-load-theme original)
                (mapc #'disable-theme custom-enabled-themes)))))))))

;; Modus/Ef themes colour diff-hl by background only.  Draw the bars in that
;; colour instead, and drop the background so it doesn't show beside them.
;; `custom-set-faces!' re-evaluates these specs on every theme change.
(after! diff-hl
  (custom-set-faces!
    `(diff-hl-insert :foreground ,(modus-themes-get-color-value 'bg-added-fringe t)
                     :background unspecified)
    `(diff-hl-delete :foreground ,(modus-themes-get-color-value 'bg-removed-fringe t)
                     :background unspecified)
    `(diff-hl-change :foreground ,(modus-themes-get-color-value 'bg-changed-fringe t)
                     :background unspecified)))
