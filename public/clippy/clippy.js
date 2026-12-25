(function (global, factory) {
    typeof exports === 'object' && typeof module !== 'undefined' ? module.exports = factory() :
    typeof define === 'function' && define.amd ? define(factory) :
    (global = typeof globalThis !== 'undefined' ? globalThis : global || self, global.clippy = factory());
})(this, (function () { 'use strict';

    /**
     * Queue class for managing sequential async operations
     */
    class Queue {
        /**
         * @param {Function} onEmptyCallback - Called when queue becomes empty
         */
        constructor (onEmptyCallback) {
            this._queue = [];
            this._onEmptyCallback = onEmptyCallback;
        }

        /**
         * Add a function to the queue
         * @param {Function} func - Function that receives a completion callback
         */
        queue (func) {
            this._queue.push(func);

            if (this._queue.length === 1 && !this._active) {
                this._progressQueue();
            }
        }

        /**
         * Process the next item in the queue
         * @private
         */
        _progressQueue () {
            if (!this._queue.length) {
                this._onEmptyCallback();
                return;
            }

            let f = this._queue.shift();
            this._active = true;

            let completeFunction = this.next.bind(this);
            f(completeFunction);
        }

        /**
         * Clear all items from the queue
         */
        clear () {
            this._queue = [];
        }

        /**
         * Mark current operation as complete and progress to next item
         */
        next () {
            this._active = false;
            this._progressQueue();
        }
    }

    /**
     * Animator class handles frame-by-frame animation playback using sprite sheets
     */
    class Animator {
        /**
         * @param {HTMLElement} el - The element to animate
         * @param {string} path - Path to the agent's asset directory
         * @param {Object} data - Agent animation data (frames, overlays, sounds)
         * @param {Object} sounds - Map of sound names to audio URLs
         */
        constructor (el, path, data, sounds) {
            this._el = el;
            this._data = data;
            this._path = path;
            this._currentFrameIndex = 0;
            this._currentFrame = undefined;
            this._exiting = false;
            this._currentAnimation = undefined;
            this._endCallback = undefined;
            this._started = false;
            this._sounds = {};
            this.currentAnimationName = undefined;
            this.preloadSounds(sounds);
            this._overlays = [this._el];
            let curr = this._el;

            this._setupElement(this._el);

            // Create overlay elements for multi-layer animations
            for (let i = 1; i < this._data.overlayCount; i++) {
                let inner = this._setupElement(document.createElement('div'));
                curr.appendChild(inner);
                this._overlays.push(inner);
                curr = inner;
            }
        }

        /**
         * Configure an element for sprite sheet animation
         * @param {HTMLElement} el - Element to setup
         * @returns {HTMLElement}
         * @private
         */
        _setupElement (el) {
            let frameSize = this._data.framesize;
            el.style.display = 'none';
            el.style.width = frameSize[0] + 'px';
            el.style.height = frameSize[1] + 'px';
            el.style.background = "url('" + this._path + "/map.png') no-repeat";

            return el;
        }

        /**
         * Get list of all available animation names
         * @returns {string[]}
         */
        animations () {
            let r = [];
            let d = this._data.animations;
            for (let n in d) {
                r.push(n);
            }
            return r;
        }

        /**
         * Preload audio files for animations
         * @param {Object} sounds - Map of sound names to URLs
         */
        preloadSounds (sounds) {
            for (let i = 0; i < this._data.sounds.length; i++) {
                let snd = this._data.sounds[i];
                let uri = sounds[snd];
                if (!uri) continue;
                this._sounds[snd] = new Audio(uri);
            }
        }

        /**
         * Check if an animation exists
         * @param {string} name - Animation name
         * @returns {boolean}
         */
        hasAnimation (name) {
            return !!this._data.animations[name];
        }

        /**
         * Signal that current animation should exit at next opportunity
         */
        exitAnimation () {
            this._exiting = true;
        }

        /**
         * Start playing an animation
         * @param {string} animationName - Name of the animation to play
         * @param {Function} stateChangeCallback - Called with (name, state) when animation state changes
         * @returns {boolean} - True if animation exists and was started
         */
        showAnimation (animationName, stateChangeCallback) {
            this._exiting = false;

            if (!this.hasAnimation(animationName)) {
                return false;
            }

            this._currentAnimation = this._data.animations[animationName];
            this.currentAnimationName = animationName;

            if (!this._started) {
                this._step();
                this._started = true;
            }

            this._currentFrameIndex = 0;
            this._currentFrame = undefined;
            this._endCallback = stateChangeCallback;

            return true;
        }

        /**
         * Render the current frame by positioning sprite sheet backgrounds
         * @private
         */
        _draw () {
            let images = [];
            if (this._currentFrame) images = this._currentFrame.images || [];

            for (let i = 0; i < this._overlays.length; i++) {
                if (i < images.length) {
                    let xy = images[i];
                    let bg = -xy[0] + 'px ' + -xy[1] + 'px';
                    this._overlays[i].style.backgroundPosition = bg;
                    this._overlays[i].style.display = 'block';
                }
                else {
                    this._overlays[i].style.display = 'none';
                }
            }
        }

        /**
         * Determine the next frame index based on branching logic
         * @returns {number|undefined}
         * @private
         */
        _getNextAnimationFrame () {
            if (!this._currentAnimation) return undefined;
            if (!this._currentFrame) return 0;

            let currentFrame = this._currentFrame;
            let branching = this._currentFrame.branching;

            // Exit branching takes priority
            if (this._exiting && currentFrame.exitBranch !== undefined) {
                return currentFrame.exitBranch;
            }
            // Weighted random branching
            else if (branching) {
                let rnd = Math.random() * 100;
                for (let i = 0; i < branching.branches.length; i++) {
                    let branch = branching.branches[i];
                    if (rnd <= branch.weight) {
                        return branch.frameIndex;
                    }
                    rnd -= branch.weight;
                }
            }

            return this._currentFrameIndex + 1;
        }

        /**
         * Play the sound associated with the current frame
         * @private
         */
        _playSound () {
            let s = this._currentFrame.sound;
            if (!s) return;
            let audio = this._sounds[s];
            if (audio) {
                // Handle autoplay policy - catch and ignore errors when browser blocks autoplay
                audio.play().catch(() => {
                    // Silently ignore autoplay errors - browser autoplay policy prevents playback
                });
            }
        }

        /**
         * Check if we're at the last frame of the animation
         * @returns {boolean}
         * @private
         */
        _atLastFrame () {
            return this._currentFrameIndex >= this._currentAnimation.frames.length - 1;
        }

        /**
         * Advance to the next animation frame
         * @private
         */
        _step () {
            if (!this._currentAnimation) return;

            let newFrameIndex = Math.min(this._getNextAnimationFrame(), this._currentAnimation.frames.length - 1);
            let frameChanged = !this._currentFrame || this._currentFrameIndex !== newFrameIndex;
            this._currentFrameIndex = newFrameIndex;

            // Update frame data unless we're waiting at the last frame with exit branching
            if (!(this._atLastFrame() && this._currentAnimation.useExitBranching)) {
                this._currentFrame = this._currentAnimation.frames[this._currentFrameIndex];
            }

            this._draw();
            this._playSound();

            this._loop = window.setTimeout(this._step.bind(this), this._currentFrame.duration);

            // Fire callbacks when animation reaches an end state
            if (this._endCallback && frameChanged && this._atLastFrame()) {
                if (this._currentAnimation.useExitBranching && !this._exiting) {
                    this._endCallback(this.currentAnimationName, Animator.States.WAITING);
                }
                else {
                    this._endCallback(this.currentAnimationName, Animator.States.EXITED);
                }
            }
        }

        /**
         * Pause animation execution
         */
        pause () {
            window.clearTimeout(this._loop);
        }

        /**
         * Resume animation
         */
        resume () {
            this._step();
        }
    }

    /**
     * Animation state constants
     * @enum {number}
     */
    Animator.States = {
        WAITING: 1,  // Animation is waiting (e.g., for movement to complete)
        EXITED: 0    // Animation has completed and exited
    };

    /**
     * Balloon class for displaying speech bubbles next to the agent
     */
    class Balloon {
        /**
         * @param {HTMLElement} targetEl - The agent element to attach the balloon to
         */
        constructor (targetEl) {
            this._targetEl = targetEl;
            this._hidden = true;
            this._setup();
            this.WORD_SPEAK_TIME = 200;
            this.CLOSE_BALLOON_DELAY = 2000;
            this._BALLOON_MARGIN = 15;
        }

        /**
         * Create and append balloon DOM elements
         * @private
         */
        _setup () {
            this._balloon = document.createElement('div');
            this._balloon.className = 'clippy-balloon';
            this._balloon.style.display = 'none';

            const tip = document.createElement('div');
            tip.className = 'clippy-tip';

            this._content = document.createElement('div');
            this._content.className = 'clippy-content';

            this._balloon.appendChild(tip);
            this._balloon.appendChild(this._content);

            document.body.appendChild(this._balloon);
        }

        /**
         * Try different positions to keep balloon on screen
         */
        reposition () {
            let sides = ['top-left', 'top-right', 'bottom-left', 'bottom-right'];

            for (let i = 0; i < sides.length; i++) {
                let s = sides[i];
                this._position(s);
                if (!this._isOut()) break;
            }
        }

        /**
         * Position the balloon relative to the agent
         * @param {string} side - One of: top-left, top-right, bottom-left, bottom-right
         * @private
         */
        _position (side) {
            let o = this._targetEl.getBoundingClientRect();
            let h = this._targetEl.offsetHeight;
            let w = this._targetEl.offsetWidth;

            let bH = this._balloon.offsetHeight;
            let bW = this._balloon.offsetWidth;

            this._balloon.classList.remove('clippy-top-left', 'clippy-top-right', 'clippy-bottom-right', 'clippy-bottom-left');

            let left, top;
            switch (side) {
                case 'top-left':
                    left = o.left + w - bW;
                    top = o.top - bH - this._BALLOON_MARGIN;
                    break;
                case 'top-right':
                    left = o.left;
                    top = o.top - bH - this._BALLOON_MARGIN;
                    break;
                case 'bottom-right':
                    left = o.left;
                    top = o.top + h + this._BALLOON_MARGIN;
                    break;
                case 'bottom-left':
                    left = o.left + w - bW;
                    top = o.top + h + this._BALLOON_MARGIN;
                    break;
            }

            this._balloon.style.top = top + 'px';
            this._balloon.style.left = left + 'px';
            this._balloon.classList.add('clippy-' + side);
        }

        /**
         * Check if balloon is positioned outside the viewport
         * @returns {boolean}
         * @private
         */
        _isOut () {
            let o = this._balloon.getBoundingClientRect();
            let bH = this._balloon.offsetHeight;
            let bW = this._balloon.offsetWidth;

            let wW = window.innerWidth;
            let wH = window.innerHeight;

            let top = o.top;
            let left = o.left;
            let m = 5;
            if (top - m < 0 || left - m < 0) return true;
            return (top + bH + m) > wH || (left + bW + m) > wW;
        }

        /**
         * Display text in the balloon with typewriter effect
         * @param {Function} complete - Callback when speaking is done
         * @param {string} text - Text to display
         * @param {boolean} hold - If true, keep balloon open after speaking
         */
        speak (complete, text, hold) {
            this._hidden = false;
            this.show();
            let c = this._content;

            // Measure the text dimensions by temporarily setting it
            c.style.height = 'auto';
            c.style.width = 'auto';
            c.textContent = text;
            c.style.height = c.offsetHeight + 'px';
            c.style.width = c.offsetWidth + 'px';
            c.textContent = '';
            this.reposition();

            this._complete = complete;
            this._sayWords(text, hold, complete);
        }

        /**
         * Show the balloon
         */
        show () {
            if (this._hidden) return;
            this._balloon.style.display = 'block';
        }

        /**
         * Hide the balloon
         * @param {boolean} fast - If true, hide immediately without delay
         */
        hide (fast) {
            if (fast) {
                this._balloon.style.display = 'none';
                return;
            }

            this._hiding = window.setTimeout(this._finishHideBalloon.bind(this), this.CLOSE_BALLOON_DELAY);
        }

        /**
         * Complete the hide operation
         * @private
         */
        _finishHideBalloon () {
            if (this._active) return;
            this._balloon.style.display = 'none';
            this._hidden = true;
            this._hiding = null;
        }

        /**
         * Animate text appearing word by word
         * @param {string} text - Text to animate
         * @param {boolean} hold - If true, keep balloon open after speaking
         * @param {Function} complete - Callback when animation is done
         * @private
         */
        _sayWords (text, hold, complete) {
            this._active = true;
            this._hold = hold;
            let words = text.split(/[^\S-]/);
            let time = this.WORD_SPEAK_TIME;
            let el = this._content;
            let idx = 1;

            this._addWord = () => {
                if (!this._active) return;
                if (idx > words.length) {
                    delete this._addWord;
                    this._active = false;
                    if (!this._hold) {
                        complete();
                        this.hide();
                    }
                } else {
                    el.textContent = words.slice(0, idx).join(' ');
                    idx++;
                    this._loop = window.setTimeout(this._addWord, time);
                }
            };

            this._addWord();
        }

        /**
         * Close the balloon and trigger completion callback if held
         */
        close () {
            if (this._active) {
                this._hold = false;
            } else if (this._hold) {
                this._complete();
            }
        }

        /**
         * Pause the balloon animation and hide timer
         */
        pause () {
            window.clearTimeout(this._loop);
            if (this._hiding) {
                window.clearTimeout(this._hiding);
                this._hiding = null;
            }
        }

        /**
         * Resume the balloon animation or hide timer
         */
        resume () {
            if (this._addWord) {
                this._addWord();
            } else if (!this._hold && !this._hidden) {
                this._hiding = window.setTimeout(this._finishHideBalloon.bind(this), this.CLOSE_BALLOON_DELAY);
            }
        }
    }

    /**
     * Agent class represents an animated character that can move, speak, and perform actions
     */
    class Agent {
        /**
         * @param {string} path - Path to the agent's asset directory
         * @param {Object} data - Agent animation data
         * @param {Object} sounds - Map of sound names to audio URLs
         */
        constructor (path, data, sounds) {
            this.path = path;

            this._queue = new Queue(this._onQueueEmpty.bind(this));

            this._el = document.createElement('div');
            this._el.className = 'clippy';
            this._el.style.display = 'none';

            document.body.appendChild(this._el);

            this._animator = new Animator(this._el, path, data, sounds);
            this._balloon = new Balloon(this._el);

            this._setupEvents();
        }

        /**
         * Make the agent gesture towards a specific point
         * @param {number} x - X coordinate
         * @param {number} y - Y coordinate
         * @returns {boolean} - True if gesture animation was played
         */
        gestureAt (x, y) {
            let d = this._getDirection(x, y);
            let gAnim = 'Gesture' + d;
            let lookAnim = 'Look' + d;

            let animation = this.hasAnimation(gAnim) ? gAnim : lookAnim;
            return this.play(animation);
        }

        /**
         * Hide the agent
         * @param {boolean} [fast] - If true, hide immediately without animation
         * @param {Function} [callback] - Called when hide is complete
         */
        hide (fast, callback) {
            this._hidden = true;
            let el = this._el;
            this.stop();
            if (fast) {
                this._el.style.display = 'none';
                this.stop();
                this.pause();
                if (callback) callback();
                return;
            }

            return this._playInternal('Hide', function () {
                el.style.display = 'none';
                this.pause();
                if (callback) callback();
            })
        }

        /**
         * Move the agent to a specific position
         * @param {number} x - Target X coordinate
         * @param {number} y - Target Y coordinate
         * @param {number} [duration=1000] - Movement duration in milliseconds
         */
        moveTo (x, y, duration) {
            let dir = this._getDirection(x, y);
            let anim = 'Move' + dir;
            if (duration === undefined) duration = 1000;

            this._addToQueue(function (complete) {
                if (duration === 0) {
                    this._el.style.top = y + 'px';
                    this._el.style.left = x + 'px';
                    this.reposition();
                    complete();
                    return;
                }

                if (!this.hasAnimation(anim)) {
                    this._animate(this._el, { top: y, left: x }, duration, complete);
                    return;
                }

                let callback = (name, state) => {
                    if (state === Animator.States.EXITED) {
                        complete();
                    }
                    if (state === Animator.States.WAITING) {
                        this._animate(this._el, { top: y, left: x }, duration, () => {
                            this._animator.exitAnimation();
                        });
                    }
                };

                this._playInternal(anim, callback);
            }, this);
        }

        /**
         * Animate element properties over time using requestAnimationFrame
         * @param {HTMLElement} element - Element to animate
         * @param {Object} props - Properties to animate (e.g., {top: 100, left: 200})
         * @param {number} duration - Animation duration in milliseconds
         * @param {Function} [callback] - Called when animation completes
         * @private
         */
        _animate(element, props, duration, callback) {
            const start = performance.now();
            const startProps = {};

            for (let prop in props) {
                const currentValue = parseFloat(getComputedStyle(element)[prop]) || 0;
                startProps[prop] = currentValue;
            }

            // jQuery swing easing: ease-in-out
            const swing = (p) => 0.5 - Math.cos(p * Math.PI) / 2;

            const animate = (currentTime) => {
                const elapsed = currentTime - start;
                const progress = Math.min(elapsed / duration, 1);
                const eased = swing(progress);

                for (let prop in props) {
                    const startValue = startProps[prop];
                    const endValue = props[prop];
                    const currentValue = startValue + (endValue - startValue) * eased;
                    element.style[prop] = currentValue + 'px';
                }

                if (progress < 1) {
                    requestAnimationFrame(animate);
                } else if (callback) {
                    callback();
                }
            };

            requestAnimationFrame(animate);
        }

        /**
         * Internal animation playback that handles idle animation interruption
         * @param {string} animation - Animation name
         * @param {Function} callback - State change callback
         * @private
         */
        _playInternal (animation, callback) {
            // Wait for idle animation to complete before starting new animation
            if (this._isIdleAnimation() && this._idlePromise) {
                this._idlePromise.then(() => {
                    this._playInternal(animation, callback);
                });
                return;
            }

            this._animator.showAnimation(animation, callback);
        }

        /**
         * Play a named animation
         * @param {string} animation - Animation name
         * @param {number} [timeout=5000] - Timeout in milliseconds before auto-exiting
         * @param {Function} [cb] - Callback when animation completes
         * @returns {boolean} - True if animation exists and was queued
         */
        play (animation, timeout, cb) {
            if (!this.hasAnimation(animation)) return false;

            if (timeout === undefined) timeout = 5000;

            this._addToQueue(function (complete) {
                let completed = false;

                let callback = function (name, state) {
                    if (state === Animator.States.EXITED) {
                        completed = true;
                        if (cb) cb();
                        complete();
                    }
                };

                if (timeout) {
                    window.setTimeout(() => {
                        if (completed) return;
                        this._animator.exitAnimation();
                    }, timeout);
                }

                this._playInternal(animation, callback);
            }, this);

            return true;
        }

        /**
         * Show the agent
         * @param {boolean} [fast] - If true, show immediately without animation
         */
        show (fast) {
            this._hidden = false;
            if (fast) {
                this._el.style.display = 'block';
                this.resume();
                this._onQueueEmpty();
                return;
            }

            const style = getComputedStyle(this._el);

            if (style.top === 'auto' || style.left === 'auto') {
                let left = window.innerWidth * 0.8;
                let top = (window.innerHeight + window.pageYOffset) * 0.8;
                this._el.style.top = top + 'px';
                this._el.style.left = left + 'px';
            }

            this.resume();
            return this.play('Show');
        }

        /**
         * Make the agent speak text in a speech balloon
         * @param {string} text - Text to display
         * @param {boolean} [hold] - If true, keep balloon open until manually closed
         */
        speak (text, hold) {
            this._addToQueue(function (complete) {
                this._balloon.speak(complete, text, hold);
            }, this);
        }

        /**
         * Close the current speech balloon
         */
        closeBalloon () {
            this._balloon.hide();
        }

        /**
         * Add a delay to the action queue
         * @param {number} [time=250] - Delay in milliseconds
         */
        delay (time) {
            time = time || 250;

            this._addToQueue(function (complete) {
                this._onQueueEmpty();
                window.setTimeout(complete, time);
            });
        }

        /**
         * Skip the current animation
         */
        stopCurrent () {
            this._animator.exitAnimation();
            this._balloon.close();
        }

        /**
         * Stop all animations and clear the queue
         */
        stop () {
            this._queue.clear();
            this._animator.exitAnimation();
            this._balloon.hide();
        }

        /**
         * Check if an animation exists
         * @param {string} name - Animation name
         * @returns {boolean}
         */
        hasAnimation (name) {
            return this._animator.hasAnimation(name);
        }

        /**
         * Get list of all available animations
         * @returns {string[]}
         */
        animations () {
            return this._animator.animations();
        }

        /**
         * Play a random non-idle animation
         * @returns {boolean}
         */
        animate () {
            let animations = this.animations();
            let anim = animations[Math.floor(Math.random() * animations.length)];

            if (anim.indexOf('Idle') === 0) {
                return this.animate();
            }
            return this.play(anim);
        }

        /**
         * Calculate direction from agent to a point
         * @param {number} x - Target X coordinate
         * @param {number} y - Target Y coordinate
         * @returns {string} - Direction: 'Up', 'Down', 'Left', 'Right', or 'Top'
         * @private
         */
        _getDirection (x, y) {
            let rect = this._el.getBoundingClientRect();
            let h = this._el.offsetHeight;
            let w = this._el.offsetWidth;

            let centerX = (rect.left + w / 2);
            let centerY = (rect.top + h / 2);

            let a = centerY - y;
            let b = centerX - x;

            let r = Math.round((180 * Math.atan2(a, b)) / Math.PI);

            // Note: Left and Right are from the character's perspective
            if (-45 <= r && r < 45) return 'Right';
            if (45 <= r && r < 135) return 'Up';
            if (135 <= r && r <= 180 || -180 <= r && r < -135) return 'Left';
            if (-135 <= r && r < -45) return 'Down';

            return 'Top';
        }

        /**
         * Handle empty queue by transitioning to idle animation
         * @private
         */
        _onQueueEmpty () {
            if (this._hidden || this._isIdleAnimation()) return;

            let idleAnim = this._getIdleAnimation();
            this._idlePromise = new Promise(resolve => {
                this._idleResolve = resolve;
            });

            this._animator.showAnimation(idleAnim, this._onIdleComplete.bind(this));
        }


        /**
         * Handle idle animation completion
         * @param {string} name - Animation name
         * @param {number} state - Animation state
         * @private
         */
        _onIdleComplete (name, state) {
            if (state === Animator.States.EXITED) {
                if (this._idleResolve) {
                    this._idleResolve();
                }
                this._idlePromise = null;
                this._idleResolve = null;
            }
        }

        /**
         * Check if currently playing an idle animation
         * @returns {boolean}
         * @private
         */
        _isIdleAnimation () {
            let c = this._animator.currentAnimationName;
            return c && c.indexOf('Idle') === 0;
        }

        /**
         * Get a random idle animation name
         * @returns {string}
         * @private
         */
        _getIdleAnimation () {
            let animations = this.animations();
            let r = [];
            for (let i = 0; i < animations.length; i++) {
                let a = animations[i];
                if (a.indexOf('Idle') === 0) {
                    r.push(a);
                }
            }

            let idx = Math.floor(Math.random() * r.length);
            return r[idx];
        }

        /**
         * Setup event listeners for resizing and interaction
         * @private
         */
        _setupEvents () {
            window.addEventListener('resize', this.reposition.bind(this));
            this._el.addEventListener('mousedown', this._onMouseDown.bind(this));
            this._el.addEventListener('dblclick', this._onDoubleClick.bind(this));
        }

        /**
         * Handle double-click to trigger ClickedOn animation or random animation
         * @private
         */
        _onDoubleClick () {
            if (!this.play('ClickedOn')) {
                this.animate();
            }
        }

        /**
         * Reposition agent to stay within viewport bounds
         */
        reposition () {
            const style = getComputedStyle(this._el);
            if (style.display === 'none') return;
            if (style.visibility === 'hidden') return;
            if (style.width === '0' || style.height === '0') return;

            let o = this._el.getBoundingClientRect();
            let bH = this._el.offsetHeight;
            let bW = this._el.offsetWidth;

            let wW = window.innerWidth;
            let wH = window.innerHeight;

            let top = o.top;
            let left = o.left;
            let m = 5;

            if (top - m < 0) {
                top = m;
            } else if ((top + bH + m) > wH) {
                top = wH - bH - m;
            }

            if (left - m < 0) {
                left = m;
            } else if (left + bW + m > wW) {
                left = wW - bW - m;
            }

            this._el.style.left = left + 'px';
            this._el.style.top = top + 'px';
            this._balloon.reposition();
        }

        /**
         * Handle mouse down to start dragging
         * @param {MouseEvent} e
         * @private
         */
        _onMouseDown (e) {
            e.preventDefault();
            this._startDrag(e);
        }

        /**
         * Initialize drag operation
         * @param {MouseEvent} e
         * @private
         */
        _startDrag (e) {
            this.pause();
            this._balloon.hide(true);
            this._offset = this._calculateClickOffset(e);

            this._moveHandle = this._dragMove.bind(this);
            this._upHandle = this._finishDrag.bind(this);

            window.addEventListener('mousemove', this._moveHandle);
            window.addEventListener('mouseup', this._upHandle);

            this._dragUpdateLoop = window.setTimeout(this._updateLocation.bind(this), 10);
        }

        /**
         * Calculate offset between click position and agent position
         * @param {MouseEvent} e
         * @returns {{top: number, left: number}}
         * @private
         */
        _calculateClickOffset (e) {
            let mouseX = e.pageX;
            let mouseY = e.pageY;
            let o = this._el.getBoundingClientRect();
            return {
                top: mouseY - (o.top + window.pageYOffset),
                left: mouseX - (o.left + window.pageXOffset)
            }
        }

        /**
         * Update agent position during drag
         * @private
         */
        _updateLocation () {
            this._el.style.top = this._targetY + 'px';
            this._el.style.left = this._targetX + 'px';
            this._dragUpdateLoop = window.setTimeout(this._updateLocation.bind(this), 10);
        }

        /**
         * Handle mouse move during drag
         * @param {MouseEvent} e
         * @private
         */
        _dragMove (e) {
            e.preventDefault();
            let x = e.clientX - this._offset.left;
            let y = e.clientY - this._offset.top;
            this._targetX = x;
            this._targetY = y;
        }

        /**
         * Complete drag operation
         * @private
         */
        _finishDrag () {
            window.clearTimeout(this._dragUpdateLoop);
            window.removeEventListener('mousemove', this._moveHandle);
            window.removeEventListener('mouseup', this._upHandle);

            this._balloon.show();
            this.reposition();
            this.resume();
        }

        /**
         * Add a function to the action queue
         * @param {Function} func - Function to queue
         * @param {Object} [scope] - Scope to bind function to
         * @private
         */
        _addToQueue (func, scope) {
            if (scope) func = func.bind(scope);
            this._queue.queue(func);
        }

        /**
         * Pause animations and balloon
         */
        pause () {
            this._animator.pause();
            this._balloon.pause();
        }

        /**
         * Resume animations and balloon
         */
        resume () {
            this._animator.resume();
            this._balloon.resume();
        }
    }

    // Cache for loaded resources
    const _maps = {};
    const _sounds = {};
    const _data = {};
    const _dataCallbacks = {};
    const _soundsCallbacks = {};

    /**
     * Load a sprite sheet map image
     * @param {string} path - Path to agent directory
     * @returns {Promise} - Resolves when image is loaded
     * @private
     */
    function _loadMap(path) {
        let dfd = _maps[path];
        if (dfd) return dfd;

        dfd = _maps[path] = new Promise((resolve, reject) => {
            let src = path + '/map.png';
            let img = new Image();

            img.onload = resolve;
            img.onerror = reject;

            img.setAttribute('src', src);
        });

        return dfd;
    }

    /**
     * Load sound files for an agent
     * @param {string} name - Agent name
     * @param {string} path - Path to agent directory
     * @returns {Promise<Object>} - Resolves with sound map or empty object
     * @private
     */
    function _loadSounds(name, path) {
        let dfd = _sounds[name];
        if (dfd) return dfd;

        dfd = _sounds[name] = new Promise((resolve, reject) => {
            let audio = document.createElement('audio');
            let canPlayMp3 = !!audio.canPlayType && "" !== audio.canPlayType('audio/mpeg');
            let canPlayOgg = !!audio.canPlayType && "" !== audio.canPlayType('audio/ogg; codecs="vorbis"');

            if (!canPlayMp3 && !canPlayOgg) {
                resolve({});
            } else {
                let src = path + (canPlayMp3 ? '/sounds-mp3.js' : '/sounds-ogg.js');
                _soundsCallbacks[name] = { resolve, reject };
                _loadScript(src);
            }
        });

        return dfd;
    }

    /**
     * Load agent animation data
     * @param {string} name - Agent name
     * @param {string} path - Path to agent directory
     * @returns {Promise<Object>} - Resolves with agent data
     * @private
     */
    function _loadAgent(name, path) {
        let dfd = _data[name];
        if (dfd) return dfd;

        dfd = _data[name] = new Promise((resolve, reject) => {
            _dataCallbacks[name] = { resolve, reject };
        });

        let src = path + '/agent.js';
        _loadScript(src);

        return dfd;
    }

    /**
     * Dynamically load a script file
     * @param {string} src - Script URL
     * @private
     */
    function _loadScript(src) {
        let script = document.createElement('script');
        script.setAttribute('src', src);
        script.setAttribute('async', 'async');
        script.setAttribute('type', 'text/javascript');

        document.head.appendChild(script);
    }

    /**
     * Load an agent with all its assets
     * @param {string} name - Agent name (e.g., 'Clippy', 'Merlin')
     * @param {Function} successCb - Called with initialized Agent instance
     * @param {Function} [failCb] - Called if loading fails
     * @param {string} [base_path] - Custom base path for agent assets
     */
    function load(name, successCb, failCb, base_path) {
        base_path = base_path || window.CLIPPY_CDN || 'https://cdn.jsdelivr.net/gh/pi0/clippyjs@master/assets/agents/';

        let path = base_path + name;
        let mapDfd = _loadMap(path);
        let agentDfd = _loadAgent(name, path);
        let soundsDfd = _loadSounds(name, path);

        let data;
        agentDfd.then(function (d) {
            data = d;
        });

        let sounds;
        soundsDfd.then(function (d) {
            sounds = d;
        });

        let cb = function () {
            let a = new Agent(path, data, sounds);
            successCb(a);
        };

        Promise.all([mapDfd, agentDfd, soundsDfd]).then(cb).catch(failCb);
    }

    /**
     * Called by agent.js files to register agent data
     * This function is called by dynamically loaded agent scripts
     * @param {string} name - Agent name
     * @param {Object} data - Agent animation data
     */
    function ready(name, data) {
        let callbacks = _dataCallbacks[name];
        if (callbacks && callbacks.resolve) {
            callbacks.resolve(data);
        }
    }

    /**
     * Called by sound files to register sound data
     * This function is called by dynamically loaded sound scripts
     * @param {string} name - Agent name
     * @param {Object} data - Sound URL mappings
     */
    function soundsReady(name, data) {
        let callbacks = _soundsCallbacks[name];
        if (callbacks && callbacks.resolve) {
            callbacks.resolve(data);
        }
    }

    const clippy = {
        Agent,
        Animator,
        Queue,
        Balloon,
        load,
        ready,
        soundsReady
    };

    if (typeof window !== 'undefined') {
        window.clippy = clippy;
    }

    return clippy;

}));
//# sourceMappingURL=clippy.js.map
